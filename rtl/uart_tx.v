`timescale 1ns/1ps
// UART transmitter, 8N1: one low start bit, eight data bits (least
// significant first), one high stop bit, no parity. The line idles high.
//
// Intended clock: 1.8432 MHz, which divides exactly into both rates.
//   baud_sel = 0   9,600 baud    192 clocks per bit
//   baud_sel = 1   115,200 baud   16 clocks per bit
//
// A request is accepted on a rising clock edge when start = 1 and busy = 0.
// data and baud_sel are copied then, so later changes cannot affect the frame.
// Requests made while busy are ignored, not queued.
// rst is synchronous, active high, and abandons any frame in progress.
module uart_tx (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,
    input  wire [7:0] data,
    input  wire       baud_sel,
    output reg        tx,
    output wire       busy
);
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;

    reg [1:0] state;
    reg [7:0] clk_count;   // clocks already spent on the current bit
    reg [2:0] bit_index;   // data bit currently on the line
    reg [7:0] data_reg;
    reg       baud_reg;

    // Counting starts at zero, so the last clock of a bit is divisor - 1.
    wire [7:0] last_clk = baud_reg ? 8'd15 : 8'd191;
    wire       bit_done = (clk_count == last_clk);

    assign busy = (state != IDLE);

    always @(posedge clk) begin
        if (rst) begin
            state     <= IDLE;
            clk_count <= 8'd0;
            bit_index <= 3'd0;
            data_reg  <= 8'd0;
            baud_reg  <= 1'b0;
            tx        <= 1'b1;
        end else begin
            case (state)
                IDLE: begin
                    clk_count <= 8'd0;
                    bit_index <= 3'd0;
                    tx        <= 1'b1;
                    if (start) begin
                        data_reg <= data;
                        baud_reg <= baud_sel;
                        tx       <= 1'b0;
                        state    <= START;
                    end
                end
                START: begin
                    clk_count <= clk_count + 8'd1;
                    if (bit_done) begin
                        clk_count <= 8'd0;
                        tx        <= data_reg[0];
                        state     <= DATA;
                    end
                end
                DATA: begin
                    clk_count <= clk_count + 8'd1;
                    if (bit_done) begin
                        clk_count <= 8'd0;
                        if (bit_index == 3'd7) begin
                            tx    <= 1'b1;
                            state <= STOP;
                        end else begin
                            tx        <= data_reg[bit_index + 3'd1];
                            bit_index <= bit_index + 3'd1;
                        end
                    end
                end
                STOP: begin
                    clk_count <= clk_count + 8'd1;
                    if (bit_done) begin
                        clk_count <= 8'd0;
                        state     <= IDLE;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
