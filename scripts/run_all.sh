#!/usr/bin/env bash
#
# Compile and run every self-checking testbench in tb/.
#
#   ./scripts/run_all.sh
#
# Each testbench prints its own PASS/FAIL summary; this script prints one line
# per testbench and exits non-zero if any of them fails or does not compile.
# Build products (binaries, logs, VCD dumps) go to sim_out/, which git ignores.
# Set IVERILOG, VVP or BUILD_DIR to override the defaults.

set -u

cd "$(dirname "$0")/.." || exit 1

IVERILOG=${IVERILOG:-iverilog}
VVP=${VVP:-vvp}
BUILD=${BUILD_DIR:-sim_out}

for tool in "$IVERILOG" "$VVP"; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "error: $tool not found. Install Icarus Verilog 11 or newer." >&2
        exit 1
    fi
done

mkdir -p "$BUILD"

# testbench:design file under test
tests="
tb_Traction_ABS_System:Traction_ABS_System
tb_Smart_RPM_Limiter:Smart_RPM_Limiter
tb_Active_Spoiler_System:Active_Spoiler_System
tb_parking_system:Advanced_Parking_System
tb_Drive_Mode_Controller:Drive_Mode_Controller
"

passed=0
failed=0

for entry in $tests; do
    tb=${entry%%:*}
    rtl=${entry##*:}
    log="$BUILD/$tb.log"
    exe="$tb.vvp"

    printf '%-28s ' "$tb"

    if ! "$IVERILOG" -g2012 -o "$BUILD/$exe" "tb/$tb.v" "rtl/$rtl.v" > "$log" 2>&1; then
        echo "COMPILE FAILED   (see $log)"
        failed=$((failed + 1))
        continue
    fi

    ( cd "$BUILD" && "$VVP" "$exe" ) > "$log" 2>&1
    status=$?

    if [ "$status" -ne 0 ] || ! grep -q '^RESULT: PASS' "$log"; then
        line=$(grep -m1 '^RESULT:' "$log")
        echo "FAIL  ${line:-no result line, vvp exited $status}  (see $log)"
        failed=$((failed + 1))
    else
        echo "$(grep -m1 '^RESULT:' "$log" | sed 's/^RESULT: //')"
        passed=$((passed + 1))
    fi
done

echo
if [ "$failed" -ne 0 ]; then
    echo "RESULT: FAIL - $failed of $((passed + failed)) testbenches failed"
    exit 1
fi
echo "RESULT: PASS - all $passed testbenches passed"
exit 0
