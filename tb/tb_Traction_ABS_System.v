`timescale 1ns / 1ps
//
// Self-checking testbench for traction_ABS_System.
//
// Every case drives the inputs, waits one clock for the registered outputs, then
// compares each output against the value the RTL is written to produce:
//   brake down -> final_motor_pwm is forced to 0, abs_brake_pulse toggles every
//                 clock while front - rear > 15 (MAX_SLIP), otherwise it sits at 1
//   brake up   -> motor PWM passes straight through, or is halved while
//                 rear - front > 15
// The run ends with a PASS/FAIL summary and writes sim_traction_abs.vcd.

module tb_Traction_ABS_System;

    localparam integer MAX_SLIP = 15;   // mirrors localparam MAX_SLIP in the RTL

    reg clk;
    reg rst;
    reg [7:0] front_wheel_speed;
    reg [7:0] rear_wheel_speed;
    reg brake_pedal;
    reg [7:0] ecu_motor_pwm_in;

    wire [7:0] final_motor_pwm;
    wire abs_brake_pulse;
    wire tcs_active_led;
    wire abs_active_led;

    integer checks;
    integer errors;
    integer i;
    integer pulse_prev;

    traction_ABS_System dut (
        .clk(clk),
        .rst(rst),
        .front_wheel_speed(front_wheel_speed),
        .rear_wheel_speed(rear_wheel_speed),
        .brake_pedal(brake_pedal),
        .ecu_motor_pwm_in(ecu_motor_pwm_in),
        .final_motor_pwm(final_motor_pwm),
        .abs_brake_pulse(abs_brake_pulse),
        .tcs_active_led(tcs_active_led),
        .abs_active_led(abs_active_led)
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

    // apply one input combination and let the registered outputs settle
    task apply(input [7:0] front, input [7:0] rear, input brake, input [7:0] pwm);
        begin
            @(negedge clk);
            front_wheel_speed = front;
            rear_wheel_speed  = rear;
            brake_pedal       = brake;
            ecu_motor_pwm_in  = pwm;
            @(negedge clk);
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
        front_wheel_speed = 8'd0;
        rear_wheel_speed  = 8'd0;
        brake_pedal       = 1'b0;
        ecu_motor_pwm_in  = 8'd0;
        checks = 0;
        errors = 0;

        $dumpfile("sim_traction_abs.vcd");
        $dumpvars(0, tb_Traction_ABS_System);

        $display("==== tb_Traction_ABS_System ====");

        repeat (4) @(negedge clk);
        $display("-- asynchronous reset");
        check_int("final_motor_pwm after reset", 0, final_motor_pwm);
        check_int("abs_brake_pulse after reset", 0, abs_brake_pulse);
        check_int("abs_active_led after reset", 0, abs_active_led);
        check_int("tcs_active_led after reset", 0, tcs_active_led);
        rst = 0;
        @(negedge clk);

        $display("-- normal driving, no slip (front 95, rear 100, pwm 200)");
        apply(95, 100, 0, 200);
        check_int("final_motor_pwm", 200, final_motor_pwm);
        check_int("tcs_active_led", 0, tcs_active_led);
        check_int("abs_active_led", 0, abs_active_led);
        check_int("abs_brake_pulse", 0, abs_brake_pulse);

        $display("-- rear faster by exactly MAX_SLIP (15): no traction control");
        apply(85, 100, 0, 200);
        check_int("final_motor_pwm", 200, final_motor_pwm);
        check_int("tcs_active_led", 0, tcs_active_led);

        $display("-- rear faster by 16: traction control halves the motor PWM");
        apply(84, 100, 0, 200);
        check_int("final_motor_pwm", 100, final_motor_pwm);
        check_int("tcs_active_led", 1, tcs_active_led);
        check_int("abs_brake_pulse", 0, abs_brake_pulse);
        check_int("abs_active_led", 0, abs_active_led);

        $display("-- halving truncates: 255 -> 127, 1 -> 0");
        apply(0, 40, 0, 255);
        check_int("final_motor_pwm for pwm_in 255", 127, final_motor_pwm);
        apply(0, 40, 0, 1);
        check_int("final_motor_pwm for pwm_in 1", 0, final_motor_pwm);

        $display("-- braking, no slip: full brake pulse, motor off");
        apply(80, 75, 1, 200);
        check_int("final_motor_pwm", 0, final_motor_pwm);
        check_int("abs_brake_pulse", 1, abs_brake_pulse);
        check_int("abs_active_led", 0, abs_active_led);
        check_int("tcs_active_led", 0, tcs_active_led);

        $display("-- braking, front faster by exactly MAX_SLIP (15): no ABS");
        apply(95, 80, 1, 200);
        check_int("abs_active_led", 0, abs_active_led);
        check_int("abs_brake_pulse", 1, abs_brake_pulse);

        $display("-- braking, front faster by 16: ABS modulates the brake pulse");
        apply(96, 80, 1, 200);
        check_int("abs_active_led", 1, abs_active_led);
        check_int("tcs_active_led", 0, tcs_active_led);
        check_int("final_motor_pwm", 0, final_motor_pwm);
        pulse_prev = abs_brake_pulse;
        for (i = 0; i < 4; i = i + 1) begin
            @(negedge clk);
            check_int("abs_brake_pulse toggles every clock", pulse_prev ^ 1, abs_brake_pulse);
            pulse_prev = abs_brake_pulse;
        end

        $display("-- braking with the rear wheel faster: no ABS");
        apply(60, 90, 1, 200);
        check_int("abs_active_led", 0, abs_active_led);
        check_int("abs_brake_pulse", 1, abs_brake_pulse);
        check_int("final_motor_pwm", 0, final_motor_pwm);
        check_int("tcs_active_led", 0, tcs_active_led);

        $display("-- back off the brake: motor PWM restored, pulse released");
        apply(60, 60, 0, 128);
        check_int("final_motor_pwm", 128, final_motor_pwm);
        check_int("abs_brake_pulse", 0, abs_brake_pulse);
        check_int("abs_active_led", 0, abs_active_led);
        check_int("tcs_active_led", 0, tcs_active_led);

        $display("-- asynchronous reset clears an active ABS cycle");
        apply(96, 80, 1, 200);
        check_int("abs_active_led before reset", 1, abs_active_led);
        rst = 1;
        #1;
        check_int("abs_active_led cleared by reset", 0, abs_active_led);
        check_int("abs_brake_pulse cleared by reset", 0, abs_brake_pulse);
        check_int("final_motor_pwm cleared by reset", 0, final_motor_pwm);
        @(negedge clk);
        rst = 0;
        @(negedge clk);

        summary;
    end

endmodule
