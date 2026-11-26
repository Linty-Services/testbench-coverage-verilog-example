`timescale 1ns/1ps

module counter #(
  parameter WIDTH = 8
) (
  input  wire             clk,
  input  wire             rst_n,
  input  wire             en,
  output wire [WIDTH-1:0] count
);

  reg [WIDTH-1:0] cnt;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cnt <= {WIDTH{1'b0}};
    end else begin
      if (en) begin
        cnt <= cnt + 1'b1;
      end
    end
  end

  assign count = cnt;

endmodule
