#!/usr/bin/env bash
# Run the Verilog testbenches with QuestaSim and write coverage XML to .linty/coverage.
# With no arguments, every *_tb module is simulated.
# With a file and a module, only that testbench is simulated and its VCD is copied to:
#   ./questasim_run_tb.sh adder_tb.v adder_tb
#   .linty/coverage/testbench.vcd
set -euo pipefail

if [[ $# -ne 0 && $# -ne 2 ]]; then
  echo "Usage: questasim_run_tb.sh [testbench-file testbench-module]" >&2
  exit 1
fi

docker run --rm -i \
  --network host \
  --ulimit nofile=1024:1024 \
  -v "$HOME/git/linty/docker-questasim/license/license.dat:/opt/licenses/license.dat:ro" \
  -v "$PWD":/work \
  -w /work \
  lintyservices/questasim:latest \
  bash -s -- "$@" <<'EOF'
set -euo pipefail
tb_file="${1:-}"
tb_module="${2:-}"

cd /work
rm -rf sim_work .linty/coverage
mkdir -p sim_work .linty/coverage

shopt -s nullglob
rtl=()
tb=()
modules=()
if [[ -n "${tb_file}" ]]; then
  if [[ ! -f "${tb_file}" ]]; then
    echo "Testbench file not found: ${tb_file}" >&2
    exit 1
  fi
  tb=("${tb_file}")
  modules=("${tb_module}")
  for file in *.v *.sv; do
    if [[ "${file}" == "${tb_file}" || "${file}" == *_tb.v || "${file}" == *_tb.sv ]]; then
      continue
    fi
    rtl+=("${file}")
  done
else
  for file in *.v *.sv; do
    if [[ "${file}" == *_tb.v || "${file}" == *_tb.sv ]]; then
      tb+=("${file}")
    else
      rtl+=("${file}")
    fi
  done
  if [[ ${#tb[@]} -eq 0 ]]; then
    echo "No *_tb.v or *_tb.sv files in /work" >&2
    exit 1
  fi
  for file in "${tb[@]}"; do
    module="${file%.v}"
    module="${module%.sv}"
    modules+=("${module}")
  done
fi

echo "==> Testbenches: ${modules[*]}"
cd sim_work
rm -rf work
vlib work

if [[ ${#rtl[@]} -gt 0 ]]; then
  vlog -sv +cover=bces "${rtl[@]/#//work/}"
fi
vlog -sv "${tb[@]/#//work/}"

ran=0
failed=0
succeeded=0
outcomes=()
record_outcome() {
  local name="$1"
  local file="$2"
  local status="$3"
  local escaped_name="${name//\\/\\\\}"
  local escaped_file="${file//\\/\\\\}"
  escaped_name="${escaped_name//\"/\\\"}"
  escaped_file="${escaped_file//\"/\\\"}"
  ran=$((ran + 1))
  if [[ "${status}" == "success" ]]; then
    succeeded=$((succeeded + 1))
  else
    failed=$((failed + 1))
  fi
  outcomes+=("$(printf '    {"name":"%s","file":"%s","status":"%s"}' "${escaped_name}" "${escaped_file}" "${status}")")
}
write_testbench_results() {
  {
    printf '{\n  "run": %s,\n  "failed": %s,\n  "succeeded": %s,\n  "testbenches": [\n' \
      "${ran}" "${failed}" "${succeeded}"
    local index
    for index in "${!outcomes[@]}"; do
      if [[ "${index}" -lt "$((${#outcomes[@]} - 1))" ]]; then
        printf '%s,\n' "${outcomes[${index}]}"
      else
        printf '%s\n' "${outcomes[${index}]}"
      fi
    done
    printf '  ]\n}\n'
  } > /work/.linty/coverage/testbench-results.json
}
ucdbs=()
for index in "${!modules[@]}"; do
  module="${modules[${index}]}"
  file="${tb[${index}]}"
  echo "==> Simulating work.${module}"
  ucdb="/work/.linty/coverage/${module}.ucdb"
  # A single testbench also records every signal. +acc keeps signals that
  # optimization would otherwise remove from the waveform.
  vcd_setup=""
  vcd_flush=""
  vsim_cmd=(vsim -c -coverage)
  if [[ -n "${tb_file}" ]]; then
    vcd_setup="vcd file /work/sim_work/${module}.vcd
vcd add -r /*"
    vcd_flush="vcd flush"
    vsim_cmd+=(-voptargs=+acc)
  fi
  # onbreak catches a VHDL severity failure. onfinish stop turns a Verilog
  # $finish into that same break. A testbench that runs to completion exits 0.
  cat > "/work/sim_work/${module}.do" <<DO
${vcd_setup}
onbreak {
  ${vcd_flush}
  coverage save ${ucdb}
  quit -code 1
}
onfinish stop
run -all
${vcd_flush}
coverage save ${ucdb}
quit -code 0
DO
  if "${vsim_cmd[@]}" -do "/work/sim_work/${module}.do" "work.${module}"; then
    record_outcome "${module}" "${file}" success
  else
    record_outcome "${module}" "${file}" failure
  fi
  if [[ -f "${ucdb}" ]]; then
    ucdbs+=("${ucdb}")
  fi
done
write_testbench_results

if [[ -n "${tb_file}" && -f "/work/sim_work/${modules[0]}.vcd" ]]; then
  cp "/work/sim_work/${modules[0]}.vcd" /work/.linty/coverage/testbench.vcd
fi

if [[ ${#ucdbs[@]} -eq 0 ]]; then
  echo "No coverage database was written" >&2
  exit 1
elif [[ ${#ucdbs[@]} -eq 1 ]]; then
  mv "${ucdbs[0]}" /work/.linty/coverage/cov.ucdb
else
  vcover merge /work/.linty/coverage/cov.ucdb "${ucdbs[@]}"
  rm -f "${ucdbs[@]}"
fi

# By-file details (stmt / if / condition), not the instance summary.
# -code bces matches the plugin: statements, branches, conditions.
# Toggles are omitted; the plugin does not import them.
vcover report -xml -details -all -option -code bces -srcfile='*' \
  -output /work/.linty/coverage/cov.xml /work/.linty/coverage/cov.ucdb
# fileData paths must match the paths Linty indexes in the repository.
sed -i \
  -e 's# path="/work/# path="#g' \
  /work/.linty/coverage/cov.xml
vcover report -code bces /work/.linty/coverage/cov.ucdb

echo
echo "Coverage UCDB: .linty/coverage/cov.ucdb"
echo "Coverage XML:  .linty/coverage/cov.xml"
echo "Testbench results: .linty/coverage/testbench-results.json"
if [[ -f /work/.linty/coverage/testbench.vcd ]]; then
  echo "VCD: .linty/coverage/testbench.vcd"
fi
if [[ "${failed}" -ne 0 ]]; then
  exit 1
fi
EOF
