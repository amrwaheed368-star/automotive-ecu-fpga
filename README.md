# Automotive ECU on FPGA

Five automotive control subsystems written in Verilog/SystemVerilog, meant to run on an FPGA, each with its own testbench.

This was the final project of the NTI (National Telecommunication Institute) course *Digital Design Using FPGA*, October 2026.

## Documentation

- [Project report (PDF)](docs/ecu-nti-project-report.pdf)
- [Team presentation](docs/ecu-nti-presentation.pptx)
- [Demo video](docs/demo-video.md)

The idea behind the project: instead of one CPU running every vehicle function in turn, give each function its own circuit. All five blocks below are independent synchronous RTL modules that share a clock and reset, so in hardware they run at the same time.

## Modules

| # | Module | File | What it does | Inputs | Outputs |
|---|--------|------|--------------|--------|---------|
| 1 | `traction_ABS_System` | `rtl/Traction_ABS_System.v` | While braking, if the front wheel is faster than the rear by more than 15 counts, it toggles `abs_brake_pulse` every clock (the brake pressure modulation) and raises the ABS LED. Brake PWM is forced to 0 while the pedal is down. Off the brake, if the rear wheel is faster than the front by more than 15, the motor PWM is halved and the TCS LED comes on. | `front_wheel_speed[7:0]`, `rear_wheel_speed[7:0]`, `brake_pedal`, `ecu_motor_pwm_in[7:0]` | `final_motor_pwm[7:0]`, `abs_brake_pulse`, `abs_active_led`, `tcs_active_led` |
| 2 | `Smart_RPM_Limiter` | `rtl/Smart_RPM_Limiter.v` | Three thresholds on a 4-bit RPM value in units of 1000 rpm. Launch control (speed 0, brake down, full throttle, rpm >= 4) retards spark to hold the revs. Above 9000 rpm it retards spark; above 10000 rpm it cuts fuel. | `engine_rpm[3:0]`, `vehicle_speed[8:0]`, `brake_pedal`, `throttle_in[1:0]` | `spark_retard`, `fuel_cut` |
| 3 | `Active_Spoiler_System` | `rtl/Active_Spoiler_System.v` | Picks a target angle from speed: 0 below 80, 64 above 80, 128 above 150, and 255 (air brake) when the brake is pressed above 80. The angle moves by one step every 41 clocks, and an 8-bit PWM counter turns the angle into `spoiler_pwm`. | `vehicle_speed[8:0]`, `brake_pedal` | `spoiler_pwm`, `airbrake_led` |
| 4 | `Advanced_Parking_System` | `rtl/Advanced_Parking_System.v` | Counts clock cycles while `echo_pulse` is high. When the pulse ends, the count becomes a zone: under 2000 counts is danger, under 5000 close, under 10000 mid, otherwise far. LEDs and buzzer follow the zone, with the buzzer toggling every 31, 101 or 501 clocks depending on the zone. | `echo_pulse` | `led_green`, `led_yellow`, `led_red`, `buzzer_out` |
| 5 | `drive_Mode_Controller` | `rtl/Drive_Mode_Controller.v` | Looks up a target duty cycle from drive mode (Eco, Normal, Sport, Track) and throttle (4 steps each), ramps the duty by one step every 51 clocks, and outputs a 1-bit PWM whose duty follows that value. | `throttle_in[1:0]`, `drive_mode[1:0]` | `motor_pwm` |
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
rtl/     synthesizable design files
tb/      one self-checking testbench per module
scripts/ run_all.sh: build and run every testbench
docs/    project report (PDF)
```

There is no `constraints/` folder: no pin or timing constraints file for this project exists in the material it was assembled from, so a board build needs them written.

## Simulating with Icarus Verilog

Install Icarus Verilog 11 or newer (`sudo apt install iverilog`, `brew install icarus-verilog`, or bleyer.org/icarus on Windows).

Run the whole suite with one command:

```sh
./scripts/run_all.sh
```

It compiles and runs all five testbenches, prints one PASS/FAIL line for each, and exits non-zero if any of them fails. Binaries, logs and VCD dumps go to `sim_out/`, which git ignores.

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

All design files at once also compiles, which checks that everything elaborates together (the run-all script builds each testbench with just the module it tests):

```sh
iverilog -g2012 -o sim_all rtl/*.v tb/*.v
```

### What the testbenches check

Each testbench is self-checking. It applies stimulus, works out the expected output from the design intent, compares that with what the RTL produced, counts checks and errors, prints a PASS/FAIL summary, and writes a VCD dump (`sim_*.vcd` in the working directory) so the run can be opened in GTKWave. A failing check prints the expected and the actual value, and the run exits non-zero:

```
FAIL  final_motor_pwm: expected 200, got 100
RESULT: FAIL - 41 checks, 4 errors
```

**`tb_Traction_ABS_System.v`** (41 checks) - reset state; straight driving passes the motor PWM through unchanged; the 15-count slip boundary on both sides (15 counts does nothing, 16 engages); traction control halves the PWM and truncates odd values; braking forces the motor PWM to 0; braking with a 15-count difference leaves `abs_brake_pulse` at 1; braking with 16 counts or more toggles it every clock; a rear wheel faster than the front never triggers ABS; releasing the brake restores the PWM; the asynchronous reset clears an active ABS cycle.

**`tb_Smart_RPM_Limiter.v`** (40 checks) - reset state; the launch-control branch at 3, 4, 8, 9, 10 and 15 thousand rpm; each launch condition (speed 0, brake down, full throttle) broken one at a time; the normal branch at 0, 3, 7, 8, 9, 10, 12 and 15 thousand rpm; the asynchronous reset.

**`tb_Active_Spoiler_System.v`** (65 checks) - reset state; one angle step every 41 clocks; the 80 and 150 speed thresholds from both sides; the airbrake above 80 with the pedal down, and not at exactly 80; the brake taking priority over the highway angle; the top of the 9-bit speed range; the PWM duty (high clocks in a 256-clock window) equal to the angle in every case; the angle ramping back down to closed; the asynchronous reset.

**`tb_parking_system.v`** (59 checks) - reset state; the 2000, 5000 and 10000 count zone boundaries from both sides; the LED pattern in every zone; the buzzer toggle period per zone (31, 101 and 501 clocks) and silence in the far zone; the zone holding while no new echo arrives; a new pulse replacing the zone; the asynchronous reset.

**`tb_Drive_Mode_Controller.v`** (54 checks) - reset state; all 16 drive-mode/throttle combinations as target duty, as settled duty, and as measured PWM duty over a 256-clock window; one duty step every 51 clocks; the asynchronous reset in the middle of a ramp.

Stimulus is applied between clock edges and outputs are sampled between clock edges as well, so the checks never race the registers. To look at the signals, open the VCD a run leaves behind, for example `sim_out/sim_spoiler.vcd`, in GTKWave.

### Verified with Icarus Verilog 11.0

All five testbenches compile and run with Icarus Verilog 11.0 using `iverilog -g2012`, with no warnings, and every check passes:

```
$ ./scripts/run_all.sh
tb_Traction_ABS_System       PASS - 41 checks, 0 errors
tb_Smart_RPM_Limiter         PASS - 40 checks, 0 errors
tb_Active_Spoiler_System     PASS - 65 checks, 0 errors
tb_parking_system            PASS - 59 checks, 0 errors
tb_Drive_Mode_Controller     PASS - 54 checks, 0 errors

RESULT: PASS - all 5 testbenches passed
```

To confirm the checks are live rather than decorative, change a threshold in any of the five modules (for example `MAX_SLIP` in `Traction_ABS_System.v` from 15 to 14) and the matching testbench fails, printing the expected and actual values.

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

1. **`top_mod_ECU` is a draft.** It declares `clk`, `clk_en` and `rst_n`, but instantiates only `Advanced_Parking_System`, and connects `rst` and `echo_pulse` as implicit 1-bit nets rather than ports. It elaborates under `iverilog -g2012`, but it is not the integration of all five subsystems described in the report, and no testbench covers it.
2. **Nothing has been synthesized.** The RTL is plain synthesizable Verilog, but it has never been through synthesis: there is no board project, no timing report and no measured resource use. Everything in this repository is simulation only.
3. **No constraints file and no board project.** The RTL is synthesizable, but this repository cannot produce a bitstream without an XDC for the target board.
4. **The smoothing timers are shortened for simulation.** The spoiler moves one angle step every 41 clocks and the drive mode ramps one duty step every 51 clocks; the RTL comments note that real hardware would need values in the tens of thousands. The testbenches check the current constants, so they need updating if those are retuned.
5. **The RPM limiter precedence bug is fixed:** the hard fuel cut at 10000 rpm now takes precedence over launch control, so holding the brake at full throttle can no longer disable engine protection, and `tb_Smart_RPM_Limiter.v` checks both sides of that boundary.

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
