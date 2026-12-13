# Automotive ECU on FPGA

Five automotive control subsystems written in Verilog/SystemVerilog, meant to run on an FPGA, each with its own testbench.

This was the final project of the NTI (National Telecommunication Institute) course *Digital Design Using FPGA*, October 2026. The project report is in [`docs/ecu-nti-project-report.pdf`](docs/ecu-nti-project-report.pdf).

The idea behind the project: instead of one CPU running every vehicle function in turn, give each function its own circuit. All five blocks below are independent synchronous RTL modules that share a clock and reset, so in hardware they run at the same time.

## Modules

| # | Module | File | What it does | Inputs | Outputs |
|---|--------|------|--------------|--------|---------|
| 1 | `traction_ABS_System` | `rtl/Traction_ABS_System.v` | While braking, if the front wheel is faster than the rear by more than 15 counts, it toggles `abs_brake_pulse` every clock (the brake pressure modulation) and raises the ABS LED. Brake PWM is forced to 0 while the pedal is down. Off the brake, if the rear wheel is faster than the front by more than 15, the motor PWM is halved and the TCS LED comes on. | `front_wheel_speed[7:0]`, `rear_wheel_speed[7:0]`, `brake_pedal`, `ecu_motor_pwm_in[7:0]` | `final_motor_pwm[7:0]`, `abs_brake_pulse`, `abs_active_led`, `tcs_active_led` |
| 2 | `Smart_RPM_Limiter` | `rtl/Smart_RPM_Limiter.v` | Three thresholds on a 4-bit RPM value in units of 1000 rpm. Launch control (speed 0, brake down, full throttle, rpm >= 4) retards spark to hold the revs. Above 9000 rpm it retards spark; above 10000 rpm it cuts fuel. | `engine_rpm[3:0]`, `vehicle_speed[8:0]`, `brake_pedal`, `throttle_in[1:0]` | `spark_retard`, `fuel_cut` |
| 3 | `Active_Spoiler_System` | `rtl/Active_Spoiler_System.v` | Picks a target angle from speed: 0 below 80, 64 above 80, 128 above 150, and 255 (air brake) when the brake is pressed above 80. The angle moves by one step every 40 clocks, and an 8-bit PWM counter turns the angle into `spoiler_pwm`. | `vehicle_speed[8:0]`, `brake_pedal` | `spoiler_pwm`, `airbrake_led` |
| 4 | `Advanced_Parking_System` | `rtl/Advanced_Parking_System.v` | Counts clock cycles while `echo_pulse` is high. When the pulse ends, the count becomes a zone: under 2000 counts is danger, under 5000 close, under 10000 mid, otherwise far. LEDs and buzzer follow the zone, with the buzzer toggling every 30, 100 or 500 counts depending on the zone. | `echo_pulse` | `led_green`, `led_yellow`, `led_red`, `buzzer_out` |
| 5 | `drive_Mode_Controller` | `rtl/Drive_Mode_Controller.v` | Looks up a target duty cycle from drive mode (Eco, Normal, Sport, Track) and throttle (4 steps each), ramps the duty by one step every 50 clocks, and outputs a 1-bit PWM whose duty follows that value. | `throttle_in[1:0]`, `drive_mode[1:0]` | `motor_pwm` |
| - | `top_mod_ECU` | `rtl/top_mod_ECU.v` | Draft top level. See [Known gaps](#known-gaps). | `clk`, `clk_en`, `rst_n` | `led_green`, `led_yellow`, `led_red`, `buzzer_out` |

Every module has `clk` and `rst` (asynchronous, active high).

## Block diagram

Each module is its own block. `clk` and `rst` go to all of them; the blocks do not talk to each other in RTL.

```
  clk, rst ------------------> to every block

  front_wheel_speed[7:0] ---+--> [ Traction_ABS_System ] --> final_motor_pwm[7:0]
  rear_wheel_speed[7:0]  ---+                            --> abs_brake_pulse
  brake_pedal            ---+                            --> abs_active_led
  ecu_motor_pwm_in[7:0]  ---+                            --> tcs_active_led

  engine_rpm[3:0]        ---+--> [ Smart_RPM_Limiter ] --> spark_retard
  vehicle_speed[8:0]     ---+                          --> fuel_cut
  brake_pedal            ---+
  throttle_in[1:0]       ---+

  vehicle_speed[8:0]     ---+--> [ Active_Spoiler_System ] --> spoiler_pwm
  brake_pedal            ---+                              --> airbrake_led

  echo_pulse             ---+--> [ Advanced_Parking_System ] --> led_green
                                                             --> led_yellow
                                                             --> led_red
                                                             --> buzzer_out

  throttle_in[1:0]       ---+--> [ drive_Mode_Controller ] --> motor_pwm
  drive_mode[1:0]        ---+
```

## Repository layout

```
rtl/    synthesizable design files
tb/     one testbench per module
docs/   project report (PDF)
```

There is no `constraints/` folder: no pin or timing constraints file for this project exists in the material it was assembled from, so a board build needs them written.

## Simulating with Icarus Verilog

Install Icarus Verilog 11 or newer (`sudo apt install iverilog`, `brew install icarus-verilog`, or bleyer.org/icarus on Windows).

Compile one module with its testbench and run it:

```sh
# ABS + traction control
iverilog -g2012 -o sim_abs tb/tb_Traction_ABS_System.v rtl/Traction_ABS_System.v && vvp sim_abs

# Smart RPM limiter
iverilog -g2012 -o sim_rpm tb/tb_Smart_RPM_Limiter.v rtl/Smart_RPM_Limiter.v && vvp sim_rpm

# Active spoiler
iverilog -g2012 -o sim_spoiler tb/tb_Active_Spoiler_System.v rtl/Active_Spoiler_System.v && vvp sim_spoiler

# Parking assist
iverilog -g2012 -o sim_parking tb/tb_parking_system.v rtl/Advanced_Parking_System.v && vvp sim_parking

# Drive mode controller
iverilog -g2012 -o sim_drive tb/tb_Drive_Mode_Controller.v rtl/Drive_Mode_Controller.v && vvp sim_drive
```

All design files at once also compiles:

```sh
iverilog -g2012 -o sim_all rtl/*.v tb/*.v
```

### Testbench output

Each testbench drives its module through a set of cases and prints a completion line when it is done:

| Testbench | Module under test | Prints |
|-----------|-------------------|--------|
| `tb_Traction_ABS_System.v` | `traction_ABS_System` | `test Complete.` |
| `tb_Smart_RPM_Limiter.v` | `Smart_RPM_Limiter` | ` test COMPLETE ` |
| `tb_Active_Spoiler_System.v` | `Active_Spoiler_System` | `test COMPLETE` |
| `tb_parking_system.v` | `Advanced_Parking_System` | `TEST COMPLETE` |
| `tb_Drive_Mode_Controller.v` | `drive_Mode_Controller` | `TEST COMPLETE` |

The stimulus each one applies:

- **ABS:** normal driving with 5 counts of slip, 30 counts of slip with the pedal up (traction control), gentle braking, 40 counts of slip with the pedal down (ABS), then straight cruising.
- **RPM limiter:** the launch-control combination at 3, 4, 5 and 8 thousand rpm, then a sweep through 4, 7, 9, 7, 10 and 3 thousand rpm at speed.
- **Spoiler:** speed 50, 100, 160, then braking at 90 and at 70.
- **Parking:** echo pulses of 12000, 7000, 3500 and 1000 counts, one per zone.
- **Drive mode:** Eco at three throttle steps, Sport at full and zero throttle, Track at the first step, Normal at the first step, then a reset.

The testbenches do not assert pass or fail and do not write a waveform file, so a run shows the completion line and nothing else. To look at signals, add a dump to the testbench you want to inspect:

```verilog
initial begin
    $dumpfile("sim.vcd");
    $dumpvars(0, tb_Traction_ABS_System);
end
```

then run `vvp sim_abs` and open `sim.vcd` in GTKWave.

### Verified with Icarus Verilog 11.0

All five testbenches compile and run with Icarus Verilog 11.0. The only diagnostic is a width warning in the spoiler testbench (see below).

```
tb_Traction_ABS_System    -> test Complete.
tb_Smart_RPM_Limiter      ->  test COMPLETE
tb_Active_Spoiler_System  -> warning: Port 3 (vehicle_speed) of Active_Spoiler_System expects 9 bits, got 8.
                             test COMPLETE
tb_parking_system         -> TEST COMPLETE
tb_Drive_Mode_Controller  -> TEST COMPLETE
```

## Opening it in Vivado

There is no Vivado project archive in this repository, so start one:

1. **File > Project > New**, choose the part or board you are targeting.
2. **Add Sources > Add or create design sources**: add the five files in `rtl/`.
3. **Add Sources > Add or create simulation sources**: add the testbenches in `tb/`.
4. Set the top module for the run you want. For a single subsystem, pick that module and its testbench. `top_mod_ECU` is a draft and does not integrate the five modules yet (see below).
5. **Run Simulation > Run Behavioral Simulation**.
6. For a board build you also need an XDC file for your part: none exists in this project, so the pin assignments have to be written before synthesis can produce a usable bitstream.

The five subsystems are plain synthesizable RTL with one clock and asynchronous resets. No vendor primitives, IP cores or memory blocks are used.

## Known gaps

1. **The testbenches are stimulus, not self-checking.** They apply inputs, wait, and print a completion message. Nothing compares outputs against expected values, so a green run does not by itself prove the logic. Reading the waveforms is still how this project was verified.
2. **Width mismatch in the spoiler testbench.** `tb_Active_Spoiler_System.v` declares `vehicle_speed` as 8 bits, while `Active_Spoiler_System` expects 9. Icarus pads a high bit and warns, so the 8-bit test values are not what the module sees above 127.
3. **`top_mod_ECU` is a draft.** It declares `clk`, `clk_en` and `rst_n`, but instantiates only `Advanced_Parking_System`, and connects `rst` and `echo_pulse` as implicit 1-bit nets rather than ports. It elaborates in Icarus Verilog, but it is not the integration of all five subsystems described in the report.
4. **No constraints file and no board project.** The RTL is synthesizable, but this repository cannot produce a bitstream without an XDC for the target board.

## Demo video

[ECU FPGA Demo](https://youtu.be/cAFjfRypeGs) (`https://youtu.be/cAFjfRypeGs`), published on Aly Hamdy's YouTube channel.

## Team

**Supervisors (NTI)**
- Eng. Mohammed Salah Aboshosha
- Eng. Omar Mostafa Aladawy

**Project team**
- Amr Waheed Mohammed
- Aly Hamdy Aly
- Abdelrahman Youssef
- Zeyad Khaled Abd Elhamid
- Adham Amr Mohammed

The project report in `docs/` documents the design of each subsystem.

## License

There is no license file in this repository. The work is shared coursework by the team listed above.
