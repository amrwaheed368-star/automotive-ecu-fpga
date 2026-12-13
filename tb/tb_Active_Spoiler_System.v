`timescale 1ns / 1ps
//
// Self-checking testbench for Active_Spoiler_System.
//
// The RTL picks target_angle from vehicle_speed and brake_pedal, moves
// current_angle one step every 41 clocks, and turns current_angle into the duty
// cycle of spoiler_pwm with an 8-bit free-running counter. For each speed/brake
// case this testbench waits for the ramp to finish, then checks target_angle,
// current_angle, airbrake_led, and the number of clocks spoiler_pwm is high in
// one 256-clock PWM window (which must equal current_angle).
//
// vehicle_speed is 9 bits here, matching the module port.
// The run ends with a PASS/FAIL summary and writes sim_spoiler.vcd.

module tb_Active_Spoiler_System;

    localparam integer STEP_CLOCKS = 41;   // the RTL moves the angle every 41 clocks
    localparam integer PWM_STEPS   = 256;  // the PWM counter is 8 bits wide

    reg clk;
    reg rst;
    reg [8:0] vehicle_speed;
    reg brake_pedal;

    wire spoiler_pwm;
    wire airbrake_led;

    integer checks;
    integer errors;
    integer duty;
    integer step_period;

    Active_Spoiler_System dut (
        .clk(clk),
        .rst(rst),
        .vehicle_speed(vehicle_speed),
        .brake_pedal(brake_pedal),
        .spoiler_pwm(spoiler_pwm),
        .airbrake_led(airbrake_led)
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

    // wait until the angle has reached the target (bounded so a stuck ramp cannot hang the run)
    task wait_settle;
        integer n;
        begin
            n = 0;
            while (dut.current_angle !== dut.target_angle && n < (STEP_CLOCKS * 256 + 200)) begin
                @(negedge clk);
                n = n + 1;
            end
        end
    endtask

    // count how many of the next 256 clocks spoiler_pwm is high
    task measure_duty;
        integer i;
        begin
            duty = 0;
            for (i = 0; i < PWM_STEPS; i = i + 1) begin
                @(negedge clk);
                if (spoiler_pwm) duty = duty + 1;
            end
        end
    endtask

    // clocks between two consecutive angle steps
    task measure_step_period;
        reg [7:0] prev;
        integer n;
        begin
            @(negedge clk);
            prev = dut.current_angle;
            n = 0;
            while (dut.current_angle == prev && n < 2000) begin
                @(negedge clk);
                n = n + 1;
            end
            prev = dut.current_angle;
            n = 0;
            while (dut.current_angle == prev && n < 2000) begin
                @(negedge clk);
                n = n + 1;
            end
            step_period = n;
        end
    endtask

    task case_check(input [8:0] speed, input brake, input integer exp_angle, input integer exp_airbrake);
        begin
            @(negedge clk);
            vehicle_speed = speed;
            brake_pedal   = brake;
            @(negedge clk);      // one clock so the combinational target_angle follows the new inputs
            wait_settle;
            $display("-- speed %0d, brake %0d (expected angle %0d, airbrake %0d)",
                     speed, brake, exp_angle, exp_airbrake);
            check_int("target_angle", exp_angle, dut.target_angle);
            check_int("current_angle after ramp", exp_angle, dut.current_angle);
            check_int("airbrake_led", exp_airbrake, airbrake_led);
            measure_duty;
            check_int("spoiler_pwm high clocks per 256", exp_angle, duty);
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
        vehicle_speed = 9'd0;
        brake_pedal   = 1'b0;
        checks = 0;
        errors = 0;

        $dumpfile("sim_spoiler.vcd");
        $dumpvars(0, tb_Active_Spoiler_System);

        $display("==== tb_Active_Spoiler_System ====");

        repeat (4) @(negedge clk);
        $display("-- asynchronous reset");
        check_int("current_angle after reset", 0, dut.current_angle);
        check_int("target_angle after reset", 0, dut.target_angle);
        check_int("airbrake_led after reset", 0, airbrake_led);
        check_int("spoiler_pwm after reset", 0, spoiler_pwm);
        rst = 0;
        @(negedge clk);

        $display("-- ramp rate: one angle step every 41 clocks");
        @(negedge clk);
        vehicle_speed = 9'd151;      // target 128
        brake_pedal   = 1'b0;
        measure_step_period;
        check_int("clocks between two angle steps", STEP_CLOCKS, step_period);
        wait_settle;
        check_int("current_angle after ramp", 128, dut.current_angle);
        measure_duty;
        check_int("spoiler_pwm high clocks per 256", 128, duty);

        $display("-- angle selection from speed");
        case_check(9'd0,   1'b0, 0,   0);
        case_check(9'd50,  1'b0, 0,   0);
        case_check(9'd80,  1'b0, 0,   0);      // boundary: 80 is not > 80
        case_check(9'd81,  1'b0, 64,  0);
        case_check(9'd150, 1'b0, 64,  0);      // boundary: 150 is not > 150
        case_check(9'd151, 1'b0, 128, 0);
        case_check(9'd300, 1'b0, 128, 0);
        case_check(9'd511, 1'b0, 128, 0);      // top of the 9-bit range

        $display("-- airbrake from the brake pedal above the city threshold");
        case_check(9'd80,  1'b1, 0,   0);      // boundary: brake alone is not enough
        case_check(9'd81,  1'b1, 255, 1);
        case_check(9'd151, 1'b1, 255, 1);      // brake wins over the highway angle
        case_check(9'd200, 1'b1, 255, 1);

        $display("-- brake released: angle ramps back down");
        case_check(9'd0,   1'b0, 0,   0);

        $display("-- asynchronous reset clears a raised spoiler");
        case_check(9'd200, 1'b0, 128, 0);
        rst = 1;
        #1;
        check_int("current_angle cleared by reset", 0, dut.current_angle);
        check_int("airbrake_led cleared by reset", 0, airbrake_led);
        @(negedge clk);
        rst = 0;
        @(negedge clk);

        summary;
    end

endmodule
