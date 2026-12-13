`timescale 1ns / 1ps
//
// Self-checking testbench for drive_Mode_Controller.
//
// The RTL looks up a target duty from (drive_mode, throttle_in), moves
// current_duty one step every 51 clocks, and turns current_duty into the duty
// cycle of motor_pwm with an 8-bit free-running counter. For all 16
// mode/throttle combinations this testbench checks target_duty, current_duty
// once the ramp has finished, and the number of clocks motor_pwm is high in one
// 256-clock PWM window (which must equal current_duty). It also checks the ramp
// rate and the asynchronous reset.
// The run ends with a PASS/FAIL summary and writes sim_drive_mode.vcd.

module tb_Drive_Mode_Controller;

    localparam integer STEP_CLOCKS = 51;   // the RTL moves the duty every 51 clocks
    localparam integer PWM_STEPS   = 256;  // the PWM counter is 8 bits wide

    reg clk;
    reg rst;
    reg [1:0] throttle_in;
    reg [1:0] drive_mode;

    wire motor_pwm;

    integer checks;
    integer errors;
    integer duty;
    integer step_period;

    drive_Mode_Controller dut (
        .clk(clk),
        .rst(rst),
        .throttle_in(throttle_in),
        .drive_mode(drive_mode),
        .motor_pwm(motor_pwm)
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

    // count how many of the next 256 clocks motor_pwm is high
    task measure_duty;
        integer i;
        begin
            duty = 0;
            for (i = 0; i < PWM_STEPS; i = i + 1) begin
                @(negedge clk);
                if (motor_pwm) duty = duty + 1;
            end
        end
    endtask

    // clocks between two consecutive duty steps
    task measure_step_period;
        reg [7:0] prev;
        integer n;
        begin
            @(negedge clk);
            prev = dut.current_duty;
            n = 0;
            while (dut.current_duty == prev && n < 2000) begin
                @(negedge clk);
                n = n + 1;
            end
            prev = dut.current_duty;
            n = 0;
            while (dut.current_duty == prev && n < 2000) begin
                @(negedge clk);
                n = n + 1;
            end
            step_period = n;
        end
    endtask

    task case_check(input [1:0] mode, input [1:0] throttle, input integer exp_duty, input [8*24-1:0] mode_name);
        integer n;
        begin
            @(negedge clk);
            drive_mode  = mode;
            throttle_in = throttle;
            @(negedge clk);
            $display("-- %0s mode, throttle %0b (expected duty %0d)", mode_name, throttle, exp_duty);
            check_int("target_duty", exp_duty, dut.target_duty);
            n = 0;
            while (dut.current_duty !== dut.target_duty && n < (STEP_CLOCKS * 256 + 200)) begin
                @(negedge clk);
                n = n + 1;
            end
            check_int("current_duty after ramp", exp_duty, dut.current_duty);
            measure_duty;
            check_int("motor_pwm high clocks per 256", exp_duty, duty);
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
        throttle_in = 2'b00;
        drive_mode  = 2'b00;
        checks = 0;
        errors = 0;

        $dumpfile("sim_drive_mode.vcd");
        $dumpvars(0, tb_Drive_Mode_Controller);

        $display("==== tb_Drive_Mode_Controller ====");

        repeat (4) @(negedge clk);
        $display("-- asynchronous reset");
        check_int("current_duty after reset", 0, dut.current_duty);
        check_int("motor_pwm after reset", 0, motor_pwm);
        rst = 0;
        @(negedge clk);

        $display("-- Eco mode (drive_mode 00): half of the throttle scale");
        case_check(2'b00, 2'b00, 0,   "Eco");
        case_check(2'b00, 2'b01, 32,  "Eco");
        case_check(2'b00, 2'b10, 64,  "Eco");
        case_check(2'b00, 2'b11, 128, "Eco");

        $display("-- Normal mode (drive_mode 01)");
        case_check(2'b01, 2'b11, 255, "Normal");
        case_check(2'b01, 2'b10, 128, "Normal");
        case_check(2'b01, 2'b01, 64,  "Normal");
        case_check(2'b01, 2'b00, 0,   "Normal");

        $display("-- Sport mode (drive_mode 10)");
        case_check(2'b10, 2'b01, 128, "Sport");
        case_check(2'b10, 2'b10, 192, "Sport");
        case_check(2'b10, 2'b11, 255, "Sport");
        case_check(2'b10, 2'b00, 0,   "Sport");

        $display("-- Track mode (drive_mode 11)");
        case_check(2'b11, 2'b01, 192, "Track");
        case_check(2'b11, 2'b10, 255, "Track");
        case_check(2'b11, 2'b11, 255, "Track");
        case_check(2'b11, 2'b00, 0,   "Track");

        $display("-- ramp rate: one duty step every 51 clocks");
        @(negedge clk);
        drive_mode  = 2'b01;
        throttle_in = 2'b11;         // target 255 from 0
        measure_step_period;
        check_int("clocks between two duty steps", STEP_CLOCKS, step_period);

        $display("-- asynchronous reset in the middle of a ramp");
        repeat (120) @(negedge clk);
        check_int("current_duty is mid-ramp", 1, (dut.current_duty > 0 && dut.current_duty < 255));
        rst = 1;
        #1;
        check_int("current_duty cleared by reset", 0, dut.current_duty);
        check_int("motor_pwm low after reset", 0, motor_pwm);
        @(negedge clk);
        rst = 0;
        @(negedge clk);

        summary;
    end

endmodule
