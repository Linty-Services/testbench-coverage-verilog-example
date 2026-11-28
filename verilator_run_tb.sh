#!/usr/bin/env bash
# Run the Verilog testbenches with Verilator and write an LCOV tracefile to .linty/coverage.
# Collects line and branch coverage.
# With no arguments, every *_tb module is simulated.
# With a file and a module, only that testbench is simulated and its VCD is copied to:
#   ./verilator_run_tb.sh adder_tb.v adder_tb
#   .linty/coverage/testbench.vcd
set -euo pipefail

if [[ $# -ne 0 && $# -ne 2 ]]; then
  echo "Usage: verilator_run_tb.sh [testbench-file testbench-module]" >&2
  exit 1
fi

IMAGE="${VERILATOR_IMAGE:-verilator/verilator:latest}"

docker run --rm -i --entrypoint bash \
  --user "$(id -u):$(id -g)" \
  -e HOME=/tmp \
  -v "$PWD":/work \
  -w /work \
  "$IMAGE" -s -- "$@" <<'EOF'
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
if [[ ${#rtl[@]} -eq 0 ]]; then
  echo "No RTL files in /work" >&2
  exit 1
fi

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
dats=()
for i in "${!modules[@]}"; do
  module="${modules[$i]}"
  file="${tb[$i]}"
  echo "==> ${module}"
  mdir="sim_work/${module}"
  rm -rf "${mdir}"
  top="${module}"
  sources=("${rtl[@]}" "${file}")
  trace_args=()
  # A single testbench also records every signal. $dumpfile needs --trace.
  if [[ -n "${tb_file}" ]]; then
    cat > sim_work/linty_trace.v <<V
module linty_trace;
  ${module} tb();
  initial begin
    \$dumpfile("sim_work/${module}.vcd");
    \$dumpvars();
  end
endmodule
V
    top="linty_trace"
    sources+=(sim_work/linty_trace.v)
    trace_args=(--trace)
  fi
  verilator --binary --timing --coverage-line --coverage-branch \
    "${trace_args[@]}" \
    -Wno-fatal \
    -Mdir "${mdir}" \
    --top-module "${top}" \
    "${sources[@]}"
  dat="sim_work/${module}.dat"
  # A non-zero exit is a failure. A testbench that runs to completion exits 0.
  if "${mdir}/V${top}" +verilator+coverage+file+"${dat}"; then
    record_outcome "${module}" "${file}" success
  else
    record_outcome "${module}" "${file}" failure
  fi
  dats+=("${dat}")
done
write_testbench_results

if [[ -n "${tb_file}" && -f "/work/sim_work/${modules[0]}.vcd" ]]; then
  cp "/work/sim_work/${modules[0]}.vcd" /work/.linty/coverage/testbench.vcd
fi

verilator_coverage --annotate-min 1 --write-info sim_work/coverage.info "${dats[@]}"

# Testbenches are simulated, but their statements are not part of the report.
# Source paths are rewritten relative to the repository root.
awk -v tb_file="${tb_file}" '
  function flush(   base) {
    if (record == "" || !keep) return
    if (tn != "" && !printed) { print tn; printed = 1 }
    print record
  }
  /^TN:/ { tn = $0; next }
  /^SF:/ {
    flush()
    file = substr($0, 4)
    sub(/^\/work\//, "", file)
    base = file
    sub(/^.*\//, "", base)
    base_tb = tb_file
    sub(/^.*\//, "", base_tb)
    keep = file !~ /(^|\/)sim_work\// && base !~ /_tb\.v$/ && base !~ /_tb\.sv$/ && base != base_tb
    record = "SF:" file
    next
  }
  {
    record = record "\n" $0
    if ($0 == "end_of_record") {
      flush()
      record = ""
    }
  }
  END { flush() }
' sim_work/coverage.info > .linty/coverage/coverage.info

if [[ -f /work/.linty/coverage/testbench.vcd ]]; then
  echo "VCD: .linty/coverage/testbench.vcd"
fi
if [[ ! -s .linty/coverage/coverage.info ]]; then
  echo "Verilator wrote no RTL coverage records" >&2
  exit 1
fi
echo "LCOV report: .linty/coverage/coverage.info"
echo "Testbench results: .linty/coverage/testbench-results.json"
if [[ "${failed}" -ne 0 ]]; then
  exit 1
fi
EOF
