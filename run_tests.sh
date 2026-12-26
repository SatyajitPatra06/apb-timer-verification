#!/usr/bin/env bash
# Runs the named directed tests, then random_test with SEEDS different seeds.
set -u
mkdir -p build/logs; rm -f build/logs/*; total=0; failed=0
run() {   # name seed
  local log=build/logs/$1_$2.log
  ./build/tb_top +TEST=$1 +N=${N:-2000} +verilator+seed+$2 +verilator+coverage+file+build/logs/$1_$2.dat > $log 2>&1
  total=$((total+1))
  # A crash prints no verdict, so a pass needs the positive marker.
  if grep -q '^TEST PASSED' $log && ! grep -q '%Error' $log
  then echo "PASS  $(grep transfers $log)  (seed $2)"
  else echo "FAIL  $1 seed $2"; grep -E 'ERROR|%Error' $log | head -3; failed=$((failed+1)); fi
}
for t in "$@"; do run $t 1; done
for s in $(seq 1 ${SEEDS:-10}); do run random_test $s; done
echo "Coverage of all runs together:"
verilator_coverage build/logs/*.dat 2>/dev/null | grep covergroup
echo "$((total-failed)) of $total runs passed"
[ $failed -eq 0 ]
