`timescale 1ns/1ps
// Sends 0x53 once at 115,200 baud and saves a waveform for GTKWave.
module tb_wave;
    reg clk = 0, rst = 1, start = 0;
    reg [7:0] data = 8'h53;
    wire tx, busy;
    uart_tx dut (.clk(clk), .rst(rst), .start(start), .data(data),
                 .baud_sel(1'b1), .tx(tx), .busy(busy));
    always #271.267 clk = ~clk;
    initial begin
        $dumpfile("uart_0x53.vcd");
        $dumpvars(0, tb_wave);
        repeat (2) @(negedge clk);
        rst = 0;
        repeat (8) @(negedge clk);
        start = 1; @(negedge clk); start = 0;
        repeat (176) @(negedge clk);
        $finish;
    end
endmodule
