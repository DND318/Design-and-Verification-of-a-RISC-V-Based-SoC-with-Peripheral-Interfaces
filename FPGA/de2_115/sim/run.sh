#!/usr/bin/env bash
# Board-level simulation of de2_115_top running de2_demo (built with -DSIM). Usage: ./run.sh [0|1|all]  (SW[7] loopback)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
BUILD=$HERE/build
mkdir -p "$BUILD"

riscv64-unknown-elf-gcc -march=rv32im_zicsr -mabi=ilp32 -O2 -g -ffreestanding -fno-builtin \
  -nostdlib -nostartfiles -Wall -Wextra -DSIM -I"$ROOT/sw/include" -T "$ROOT/sw/startup/link.ld" \
  -Wl,--no-warn-rwx-segments "$ROOT/sw/startup/crt0.S" "$ROOT/sw/tests/de2_demo.c" -lgcc \
  -o "$BUILD/de2_demo_sim.elf"
python3 "$ROOT/scripts/elf2hex.py" "$BUILD/de2_demo_sim.elf" "$BUILD/de2_demo_sim" >/dev/null

RTL=$(sed -e 's/#.*//' -e '/^\s*$/d' "$ROOT/sim/rtl.f" | sed "s|^|$ROOT/|")
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
  --top-module tb_de2_115_top -Mdir "$BUILD/obj" \
  +define+PROG_PREFIX=\""$BUILD/de2_demo_sim"\" \
  $RTL "$HERE/../de2_115_top.v" "$ROOT/tb/models/i2c_eeprom_24lc32a.sv" \
  "$HERE/lcd_hd44780_model.sv" "$HERE/ds1307_model.sv" "$HERE/ssd1306_model.sv" \
  "$HERE/max6675_model.sv" "$HERE/tb_de2_115_top.sv" -I"$HERE" >"$BUILD/build.log" 2>&1 \
  || { cat "$BUILD/build.log"; exit 1; }

MODES=${1:-all}
[ "$MODES" = all ] && MODES="0 1"
status=0
for lb in $MODES; do
  echo "=== SW[7] = $lb ==="
  (cd "$HERE" && "$BUILD/obj/Vtb_de2_115_top" +LB=$lb) | tee "$BUILD/sim_lb$lb.log"
  grep -q '^TEST PASSED' "$BUILD/sim_lb$lb.log" || status=1
done
exit $status
