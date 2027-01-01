`timescale 1ns/1ps
// Self-checking testbench. It never reads the transmitter's internal state.
// The line is recorded on every clock, then decoded like a receiver would:
// sample the middle of each bit, least significant bit first.
module tb_uart_tx;
    reg clk = 0, rst = 1, start = 0, baud_sel = 0;
    reg [7:0] data = 0;
    wire tx, busy;

    uart_tx dut (.clk(clk), .rst(rst), .start(start), .data(data),
                 .baud_sel(baud_sel), .tx(tx), .busy(busy));

    always #271.267 clk = ~clk;   // 1.8432 MHz

    integer checks = 0, errors = 0, frames = 0, test_errors = 0;
    integer i, b, k, n, div, value, speed;
    reg [1919:0] line, busy_line;
    reg [7:0] decoded;
    reg stable;
    reg [8*24-1:0] test_name;

    task check;
        input ok;
        input [8*28-1:0] what;
        begin
            checks = checks + 1;
            if (ok !== 1'b1) begin
                errors = errors + 1;
                test_errors = test_errors + 1;
                if (test_errors <= 3)
                    $display("  FAIL %0s: %0s (data=%h decoded=%h speed=%0d)",
                             test_name, what, data, decoded, speed);
            end
        end
    endtask

    task begin_test;
        input [8*24-1:0] name;
        begin test_name = name; test_errors = 0; end
    endtask

    task end_test;
        $display("RESULT %0s %0s", test_name, (test_errors == 0) ? "pass" : "fail");
    endtask

    // Inputs change on falling edges, halfway between the design's active edges.
    task launch;
        input [7:0] value_in;
        input speed_in;
        begin
            data = value_in; baud_sel = speed_in; start = 1;
            @(negedge clk);
            start = 0;
        end
    endtask

    // Record one whole frame starting now, then check it. With disturb set,
    // keep requesting a different byte at the other speed while it is busy.
    task check_frame;
        input [7:0] expected;
        input speed_in;
        input disturb;
        begin
            div = speed_in ? 16 : 192;
            n = 10 * div;
            for (i = 0; i < n; i = i + 1) begin
                line[i] = tx;
                busy_line[i] = busy;
                if (disturb) begin
                    start = 1; data = ~expected; baud_sel = ~speed_in;
                end
                @(negedge clk);
            end
            if (disturb) start = 0;
            stable = 1;
            for (b = 0; b < 10; b = b + 1)
                for (k = 0; k < div; k = k + 1)
                    if (line[b*div + k] !== line[b*div + div/2]) stable = 0;
            for (b = 0; b < 8; b = b + 1)
                decoded[b] = line[(b + 1)*div + div/2];
            k = 0;
            for (i = 0; i < n; i = i + 1) if (busy_line[i] !== 1'b1) k = k + 1;
            frames = frames + 1;
            check(line[div/2] === 1'b0, "start bit low");
            check(line[9*div + div/2] === 1'b1, "stop bit high");
            check(decoded === expected, "decoded byte");
            check(stable, "exact bit width");
            check(k == 0, "busy for whole frame");
            check(busy === 1'b0 && tx === 1'b1, "idle after frame");
        end
    endtask

    initial begin
        begin_test("reset_idle");
        @(negedge clk); @(negedge clk);
        check(tx === 1'b1 && busy === 1'b0, "idle in reset");
        start = 1; data = 8'h00;
        @(negedge clk);
        check(tx === 1'b1 && busy === 1'b0, "reset beats start");
        start = 0; rst = 0;
        for (value = 0; value < 50; value = value + 1) begin
            @(negedge clk);
            check(tx === 1'b1 && busy === 1'b0, "idle without start");
        end
        end_test;

        begin_test("first_byte_55");
        for (speed = 0; speed < 2; speed = speed + 1) begin
            launch(8'h55, speed[0]); check_frame(8'h55, speed[0], 1'b0);
        end
        end_test;

        begin_test("all_256_bytes");
        for (speed = 0; speed < 2; speed = speed + 1)
            for (value = 0; value < 256; value = value + 1) begin
                launch(value[7:0], speed[0]);
                check_frame(value[7:0], speed[0], 1'b0);
            end
        end_test;

        begin_test("requests_while_busy");
        for (speed = 0; speed < 2; speed = speed + 1)
            for (value = 0; value < 4; value = value + 1) begin
                launch(8'h53 + value[7:0], speed[0]);
                check_frame(8'h53 + value[7:0], speed[0], 1'b1);
                @(negedge clk);
                check(busy === 1'b0 && tx === 1'b1, "ignored, not queued");
            end
        end_test;

        // Hold start high. Frames must follow with exactly one idle clock.
        begin_test("consecutive_frames");
        for (speed = 0; speed < 2; speed = speed + 1) begin
            data = 8'hA0; baud_sel = speed[0]; start = 1;
            @(negedge clk);
            for (value = 0; value < 5; value = value + 1) begin
                data = 8'hA1 + value[7:0];
                check_frame(8'hA0 + value[7:0], speed[0], 1'b0);
                if (value == 4) start = 0;
                @(negedge clk);
            end
        end
        end_test;

        // Reset in every one of the ten bits of a frame, at both speeds.
        // Byte 00 keeps the line low, so a return to idle is visible.
        begin_test("reset_mid_frame");
        for (speed = 0; speed < 2; speed = speed + 1)
            for (value = 0; value < 10; value = value + 1) begin
                div = speed ? 16 : 192;
                launch(8'h00, speed[0]);
                repeat (value*div + div/2) @(negedge clk);
                check(busy === 1'b1, "busy before reset");
                rst = 1; @(negedge clk);
                check(tx === 1'b1 && busy === 1'b0, "idle after reset");
                rst = 0;
                repeat (2*div) begin
                    @(negedge clk);
                    check(tx === 1'b1 && busy === 1'b0, "frame abandoned");
                end
                launch(8'h53, speed[0]); check_frame(8'h53, speed[0], 1'b0);
            end
        end_test;

        $display("SUMMARY frames=%0d checks=%0d errors=%0d", frames, checks, errors);
        $display("%0s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end

    // About twice the expected run length.
    initial begin
        repeat (1300000) @(posedge clk);
        $display("FAIL timeout");
        $finish;
    end
endmodule
