`timescale 1ns/1ps

module adder #(
  parameter WIDTH = 8
) (
  input  wire [WIDTH-1:0] a,
  input  wire [WIDTH-1:0] b,
  output wire [WIDTH-1:0] sum,
  output wire             cout
);

  wire [WIDTH:0] total;

  assign total = {1'b0, a} + {1'b0, b};
  assign sum   = total[WIDTH-1:0];
  assign cout  = total[WIDTH];

endmodule
