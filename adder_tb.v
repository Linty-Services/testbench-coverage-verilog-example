`timescale 1ns/1ps

module adder_tb;
  parameter WIDTH = 8;

  reg  [WIDTH-1:0] a = {WIDTH{1'b0}};
  reg  [WIDTH-1:0] b = {WIDTH{1'b0}};
  wire [WIDTH-1:0] sum;
  wire             cout;

  adder #(
    .WIDTH(WIDTH)
  ) dut (
    .a    (a),
    .b    (b),
    .sum  (sum),
    .cout (cout)
  );

  integer av;
  integer bv;
  integer result;

  initial begin
    for (av = 0; av < (1 << WIDTH); av = av + 1) begin
      for (bv = 0; bv < (1 << WIDTH); bv = bv + 1) begin
        a = av[WIDTH-1:0];
        b = bv[WIDTH-1:0];
        #1;
        result = av + bv;
        if (sum !== result[WIDTH-1:0]) begin
          $display("sum mismatch: got %0d expected %0d", sum, result % (1 << WIDTH));
          $finish(1);
        end
        if (result >= (1 << WIDTH)) begin
          if (cout !== 1'b1) begin
            $display("cout mismatch: expected 1");
            $finish(1);
          end
        end else if (cout !== 1'b0) begin
          $display("cout mismatch: expected 0");
          $finish(1);
        end
      end
    end

    $display("adder_tb passed");
  end

endmodule
