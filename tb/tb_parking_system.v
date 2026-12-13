`timescale 1ns / 1ps
//
// Self-checking testbench for Advanced_Parking_System.
//
// The RTL counts clocks while echo_pulse is high and turns that count into a
// zone when the pulse ends: below 2000 is danger (3), below 5000 close (2),
// below 10000 mid (1), otherwise far (0). The LEDs follow the zone, and the
// buzzer toggles every 31, 101 or 501 clocks in zone 3, 2 and 1, staying silent
// in zone 0. Each case sends one echo pulse of a known length, then checks the
// LEDs and the buzzer toggle period.
// The run ends with a PASS/FAIL summary and writes sim_parking.vcd.

module tb_Parking_System;

    localparam integer ZONE_FAR    = 0;
    localparam integer ZONE_MID    = 1;
    localparam integer ZONE_CLOSE  = 2;
    localparam integer ZONE_DANGER = 3;

    reg clk;
    reg rst;
    reg echo_pulse;

    wire led_green;
    wire led_yellow;
    wire led_red;
    wire buzzer_out;

    integer checks;
    integer errors;
    integer period;
    integer i;
    integer saw_high;

    Advanced_Parking_System dut (
        .clk(clk),
        .rst(rst),
        .echo_pulse(echo_pulse),
        .led_green(led_green),
        .led_yellow(led_yellow),
        .led_red(led_red),
        .buzzer_out(buzzer_out)
    );

    always #5 clk = ~clk;

    task check_int(input [8*48-1:0] label, input integer expected, input integer actual);
        begin
            checks = checks + 1;
            if (expected === actual) begin
                $display("  PASS  %0s = %0d", label, actual);
            end else begin
                errors = errors + 1;
                $display("  FAIL  %0s: expected %0d, got %0d", label, expected, actual);
            end
        end
    endtask

    // one echo pulse n clocks long, then let the clock edge latch the zone
    task send_echo(input integer n);
        begin
            @(negedge clk);
            echo_pulse = 1'b1;
            repeat (n) @(negedge clk);
            echo_pulse = 1'b0;
            @(negedge clk);
        end
    endtask

    // clocks between two consecutive buzzer toggles
    task measure_toggle_period(input integer maxwait);
        reg prev;
        integer n;
        begin
            prev = buzzer_out;
            n = 0;
            while (buzzer_out == prev && n < maxwait) begin
                @(negedge clk);
                n = n + 1;
            end
            prev = buzzer_out;
            n = 0;
            while (buzzer_out == prev && n < maxwait) begin
                @(negedge clk);
                n = n + 1;
            end
            period = n;
        end
    endtask

    task case_check(input integer n, input integer exp_zone, input integer exp_toggle);
        begin
            send_echo(n);
            $display("-- echo pulse of %0d clocks (expected zone %0d)", n, exp_zone);
            check_int("led_green",  (exp_zone >= 1), led_green);
            check_int("led_yellow", (exp_zone >= 2), led_yellow);
            check_int("led_red",    (exp_zone == 3), led_red);
            if (exp_zone == ZONE_FAR) begin
                saw_high = 0;
                for (i = 0; i < 600; i = i + 1) begin
                    @(negedge clk);
                    if (buzzer_out !== 1'b0) saw_high = 1;
                end
                check_int("buzzer_out high during 600 clocks", 0, saw_high);
            end else begin
                measure_toggle_period(2000);
                check_int("buzzer_out toggle period in clocks", exp_toggle, period);
            end
        end
    endtask

    task summary;
        begin
            $display("------------------------------------------------------------");
            if (errors == 0)
                $display("RESULT: PASS - %0d checks, 0 errors", checks);
            else
                $display("RESULT: FAIL - %0d checks, %0d errors", checks, errors);
            $display("------------------------------------------------------------");
            if (errors != 0) $fatal(1, "%0d of %0d checks failed", errors, checks);
            $finish;
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;
        echo_pulse = 1'b0;
        checks = 0;
        errors = 0;

        $dumpfile("sim_parking.vcd");
        $dumpvars(0, tb_Parking_System);

        $display("==== tb_Parking_System ====");

        repeat (4) @(negedge clk);
        $display("-- asynchronous reset");
        check_int("led_green after reset", 0, led_green);
        check_int("led_yellow after reset", 0, led_yellow);
        check_int("led_red after reset", 0, led_red);
        check_int("buzzer_out after reset", 0, buzzer_out);
        rst = 0;
        @(negedge clk);

        $display("-- zone thresholds and buzzer tone");
        case_check(1,     ZONE_DANGER, 31);
        case_check(1000,  ZONE_DANGER, 31);
        case_check(1999,  ZONE_DANGER, 31);   // boundary: still danger
        case_check(2000,  ZONE_CLOSE,  101);  // boundary: close
        case_check(3500,  ZONE_CLOSE,  101);
        case_check(4999,  ZONE_CLOSE,  101);  // boundary: still close
        case_check(5000,  ZONE_MID,    501);  // boundary: mid
        case_check(7000,  ZONE_MID,    501);
        case_check(9999,  ZONE_MID,    501);  // boundary: still mid
        case_check(10000, ZONE_FAR,    0);    // boundary: far
        case_check(12000, ZONE_FAR,    0);

        $display("-- the zone holds while echo_pulse stays low");
        send_echo(3500);
        check_int("led_yellow after close pulse", 1, led_yellow);
        repeat (300) @(negedge clk);
        check_int("led_yellow still set 300 clocks later", 1, led_yellow);
        check_int("led_red still clear 300 clocks later", 0, led_red);
        check_int("led_green still set 300 clocks later", 1, led_green);

        $display("-- a shorter pulse replaces the zone");
        case_check(1000, ZONE_DANGER, 31);

        $display("-- asynchronous reset clears the zone and the buzzer");
        rst = 1;
        #1;
        check_int("led_green cleared by reset", 0, led_green);
        check_int("led_red cleared by reset", 0, led_red);
        check_int("buzzer_out cleared by reset", 0, buzzer_out);
        @(negedge clk);
        rst = 0;
        @(negedge clk);

        summary;
    end

endmodule
