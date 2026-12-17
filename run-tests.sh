#!/usr/bin/env bash
# Runs every test program under all four branch prediction strategies and
# checks that its output matches test/expected/<name>.txt.
#
# The expected outputs come from compiling the same C programs natively and
# running them on the host, so they do not depend on the simulator.
#
# Usage: ./run-tests.sh [path-to-Simulator]   (default: build/Simulator)

cd "$(dirname "$0")" || exit 1

SIM="${1:-build/Simulator}"
if [ ! -x "$SIM" ] && [ ! -x "$SIM.exe" ]; then
  echo "Simulator not found at '$SIM'. Build it first (see README.md)." >&2
  exit 1
fi

TESTS="helloworld test_arithmetic test_branch test_syscall quicksort matrixmulti ackermann"
STRATEGIES="AT NT BTFNT BPB"

pass=0
fail=0
for t in $TESTS; do
  input=/dev/null
  [ -f "test/$t.in" ] && input="test/$t.in"
  expected=$(tr -d '\r' < "test/expected/$t.txt")
  for s in $STRATEGIES; do
    # Keep the program's output, drop the statistics printed after it
    actual=$("$SIM" "riscv-elf/$t.riscv" -b "$s" < "$input" | tr -d '\r' |
             sed '/^------------ STATISTICS/,$d')
    if [ "$actual" == "$expected" ]; then
      pass=$((pass + 1))
    else
      fail=$((fail + 1))
      echo "FAIL: $t (strategy $s)"
    fi
  done
done

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
