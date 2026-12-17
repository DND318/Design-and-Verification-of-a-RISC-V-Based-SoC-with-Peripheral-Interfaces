#!/usr/bin/env bash
# XSim coverage per block: compile, run all tests, merge, report
# bridge = the UVM testbench (sim/uvm_bridge.f, tb_top_bridge)
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BLOCKS="${*:-uart spi i2c timer irqc gpio bus}"
SEEDS="${SEEDS:-1}"
WORK="$ROOT/sim/work"
COV="$WORK/cov"
REP="$ROOT/sim/report/cov"
command -v xelab >/dev/null || source "$ROOT/sim/project_env.bash" >/dev/null 2>&1
command -v xelab >/dev/null || { echo "xelab not found: run 'source sim/project_env.bash' first"; exit 2; }
unset LIBRARY_PATH
mkdir -p "$WORK" "$REP"

summary=()
for b in $BLOCKS; do
  echo "== $b (compiling...)"
  bc="$COV/$b"; rm -rf "$bc" "$REP/$b"; mkdir -p "$bc" "$REP/$b"
  if [ -f "$ROOT/sim/uvm_$b.f" ] && [ ! -f "$ROOT/sim/tb_$b.f" ]; then
    fl="$ROOT/sim/uvm_$b.f"; top="tb_top_$b"; lib=(-L uvm)
  else
    fl="$ROOT/sim/tb_$b.f"; top="testbench"; lib=()
  fi
  sed -E "s#^(-i[[:space:]]+)?([^-/[:space:]][^[:space:]]*)#\1$ROOT/\2#" "$fl" > "$bc/tb.f"
  ( cd "$WORK" &&
    xvlog -sv --nolog "${lib[@]}" -f "$bc/tb.f" > "$REP/$b/xvlog.log" 2>&1 &&
    xelab -timescale 1ns/1ps --nolog "${lib[@]}" "$top" -s cov_$b -cc_type sbct \
          -cov_db_dir "$bc/db" -cov_db_name "$b" > "$REP/$b/xelab.log" 2>&1 ) \
    || { echo "   compile FAILED: sim/report/cov/$b/xvlog.log, xelab.log"; summary+=("$b: compile FAILED"); continue; }
  [ -d "$bc/db" ] && cp -r "$bc/db" "$bc/db_init"
  if [ "$top" = testbench ]; then
    tests=$(sed -n "s/^class \([A-Za-z0-9_]*\) extends ${b}_base_test.*/\1/p" "$ROOT"/testcases/$b/*.sv)
  else
    tests=$(sed -n "s/^class \([A-Za-z0-9_]*\) extends ${b}_base_test.*/\1/p" "$ROOT"/testcases/${b}_tests.sv)
  fi
  args=(); np=0; nf=0
  for s in $SEEDS; do
    for t in $tests; do
      rm -rf "$bc/db"; [ -d "$bc/db_init" ] && cp -r "$bc/db_init" "$bc/db"
      log="$REP/$b/${t}_s$s.log"
      if [ "$top" = testbench ]; then plus=(-testplusarg "$t" -testplusarg "TESTNAME=$t"); else plus=(-testplusarg "UVM_TESTNAME=$t"); fi
      ( cd "$WORK" && timeout 900 xsim cov_$b -R -sv_seed "$s" "${plus[@]}" \
            -cov_db_dir "$bc/db" -cov_db_name "$b" > "$log" 2>&1 )
      if bash "$ROOT/scripts/check_log.sh" "$log" > /dev/null; then r=PASS; np=$((np+1)); else r=FAIL; nf=$((nf+1)); fi
      echo "   $r $t seed $s"
      [ -d "$bc/db" ] && mv "$bc/db" "$bc/run_${t}_s$s"
      args+=(-cov_db_dir "$bc/run_${t}_s$s" -cov_db_name "$b")
    done
  done
  ( cd "$bc" && xcrg "${args[@]}" -merge_dir "$bc/merged" -merge_db_name "$b" \
        -report_dir "$REP/$b" -report_format all -cc_instancescount 1000 -log "$REP/$b/xcrg.log" > "$REP/$b/xcrg.out" 2>&1 ) \
    && x="report sim/report/cov/$b/" \
    || { x="xcrg FAILED (sim/report/cov/$b/xcrg.out)"; tail -5 "$REP/$b/xcrg.out" | sed 's/^/   /'; }
  summary+=("$b: tests $np PASS / $nf FAIL, $x")
done
echo "== summary"
printf '  %s\n' "${summary[@]}"
echo "Open the dashboard.html files under sim/report/cov/<block>/ (functional + code coverage)."
