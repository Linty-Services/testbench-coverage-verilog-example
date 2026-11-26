`timescale 1ns/1ps

module counter_tb;
  parameter WIDTH = 8;
  parameter CLK_PERIOD = 10;

  reg              clk = 1'b0;
  reg              rst_n = 1'b0;
  reg              en = 1'b1;
  wire [WIDTH-1:0] count;
  reg              stop = 1'b0;

  initial begin
    forever begin
      if (stop) begin
        clk = 1'b0;
        wait (stop == 1'b0);
      end else begin
        #(CLK_PERIOD / 2) clk = ~clk;
      end
    end
  end

  counter #(
    .WIDTH(WIDTH)
  ) dut (
    .clk   (clk),
    .rst_n (rst_n),
    .en    (en),
    .count (count)
  );

  integer i;
  integer expected;

  initial begin
    rst_n = 1'b0;
    #25;
    #1;
    if (count !== {WIDTH{1'b0}}) begin
      $display("count not cleared by reset");
      $finish(1);
    end

    rst_n = 1'b1;
    for (i = 1; i <= (1 << WIDTH); i = i + 1) begin
      @(posedge clk);
      #1;
      expected = i % (1 << WIDTH);
      if (count !== expected[WIDTH-1:0]) begin
        $display("count mismatch: got %0d expected %0d", count, expected);
        $finish(1);
      end
    end

    rst_n = 1'b0;
    @(posedge clk);
    #1;
    if (count !== {WIDTH{1'b0}}) begin
      $display("count not cleared by reset");
      $finish(1);
    end

    $display("counter_tb passed");
    stop = 1'b1;
  end

endmodule
