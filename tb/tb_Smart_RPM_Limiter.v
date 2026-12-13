`timescale 1ns / 1ps
//
// Self-checking testbench for Smart_RPM_Limiter.
//
// Engine protection takes precedence over launch control:
//   rpm >= 10 (hard limit): fuel cut, whatever the launch state is
//   launch control (speed 0, brake down, full throttle) below 10: rpm >= 4 retards spark
//   anything else: rpm >= 9 retards spark, rpm >= 10 cuts fuel
// Every case drives one input combination, waits one clock, and compares both
// outputs. The run ends with a PASS/FAIL summary and writes sim_rpm_limiter.vcd.

module tb_Smart_RPM_Limiter;

    reg clk;
    reg rst;
    reg [3:0] engine_rpm;
    reg [8:0] vehicle_speed;
    reg brake_pedal;
    reg [1:0] throttle_in;

    wire spark_retard;
    wire fuel_cut;

    integer checks;
    integer errors;

    Smart_RPM_Limiter dut (
        .clk(clk),
        .rst(rst),
        .engine_rpm(engine_rpm),
        .vehicle_speed(vehicle_speed),
        .brake_pedal(brake_pedal),
        .throttle_in(throttle_in),
        .spark_retard(spark_retard),
        .fuel_cut(fuel_cut)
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

    // drive one combination, wait one clock, then compare spark_retard and fuel_cut
    task case_check(input [8*52-1:0] note,
                    input [3:0] rpm, input [8:0] speed, input brake, input [1:0] throttle,
                    input integer exp_spark, input integer exp_fuel);
        begin
            @(negedge clk);
            engine_rpm    = rpm;
            vehicle_speed = speed;
            brake_pedal   = brake;
            throttle_in   = throttle;
            @(negedge clk);
            $display("-- rpm %0d000, speed %0d, brake %0d, throttle %0b  (%0s)",
                     rpm, speed, brake, throttle, note);
            check_int("spark_retard", exp_spark, spark_retard);
            check_int("fuel_cut", exp_fuel, fuel_cut);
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
        engine_rpm    = 4'd0;
        vehicle_speed = 9'd0;
        brake_pedal   = 1'b0;
        throttle_in   = 2'b00;
        checks = 0;
        errors = 0;

        $dumpfile("sim_rpm_limiter.vcd");
        $dumpvars(0, tb_Smart_RPM_Limiter);

        $display("==== tb_Smart_RPM_Limiter ====");

        repeat (4) @(negedge clk);
        $display("-- asynchronous reset");
        check_int("spark_retard after reset", 0, spark_retard);
        check_int("fuel_cut after reset", 0, fuel_cut);
        rst = 0;
        @(negedge clk);

        $display("-- launch control: speed 0, brake down, full throttle");
        case_check("below the launch threshold", 4'd3, 9'd0, 1'b1, 2'b11, 0, 0);
        case_check("at the launch threshold",    4'd4, 9'd0, 1'b1, 2'b11, 1, 0);
        case_check("above the launch threshold", 4'd8, 9'd0, 1'b1, 2'b11, 1, 0);
        case_check("just below the soft limit",  4'd8, 9'd0, 1'b1, 2'b11, 1, 0);
        case_check("at the soft limit",          4'd9, 9'd0, 1'b1, 2'b11, 1, 0);
        case_check("at the hard limit: fuel cut wins over launch control", 4'd10, 9'd0, 1'b1, 2'b11, 0, 1);
        case_check("far past the hard limit: fuel cut still wins", 4'd15, 9'd0, 1'b1, 2'b11, 0, 1);

        $display("-- launch control only applies with all three conditions");
        case_check("brake released, 10000 rpm: fuel cut",   4'd10, 9'd0, 1'b0, 2'b11, 0, 1);
        case_check("car moving, 10000 rpm: fuel cut",       4'd10, 9'd100, 1'b1, 2'b11, 0, 1);
        case_check("throttle not full: normal branch",      4'd4, 9'd0, 1'b1, 2'b10, 0, 0);

        $display("-- normal driving and engine protection");
        case_check("idle",                         4'd0, 9'd120, 1'b0, 2'b01, 0, 0);
        case_check("below the launch threshold",   4'd3, 9'd120, 1'b0, 2'b01, 0, 0);
        case_check("below the soft limit",         4'd8, 9'd200, 1'b0, 2'b11, 0, 0);
        case_check("at the soft limit: spark retard", 4'd9, 9'd200, 1'b0, 2'b11, 1, 0);
        case_check("at the hard limit: fuel cut",  4'd10, 9'd250, 1'b0, 2'b11, 0, 1);
        case_check("past the hard limit: fuel cut", 4'd15, 9'd250, 1'b0, 2'b11, 0, 1);
        case_check("back below the soft limit",    4'd7, 9'd250, 1'b0, 2'b11, 0, 0);

        $display("-- asynchronous reset clears an active fuel cut");
        case_check("fuel cut active",              4'd12, 9'd250, 1'b0, 2'b11, 0, 1);
        rst = 1;
        #1;
        check_int("fuel_cut cleared by reset", 0, fuel_cut);
        check_int("spark_retard cleared by reset", 0, spark_retard);
        @(negedge clk);
        rst = 0;
        @(negedge clk);

        summary;
    end

endmodule
