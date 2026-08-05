#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# strlen_run.sh [reps]
# Builds every strlen variant and runs each one, pinned to the last online CPU
# (uniprocessor boxes have no core 1).  Prints a per-variant CSV.
set -e
CC="${CC:-gcc} -O2 -mcpu=ev67"
PF="${PF:-256}"
VARS="${VARS:-0 1 2 3 4 5 6}"
pin=$(( $(getconf _NPROCESSORS_ONLN) - 1 ))
for v in $VARS; do
  $CC -DVAR=$v -DPF=$PF strlen_var.S strlen_bench.c -o slb_$v 2>slb_$v.err || {
    echo "BUILD FAIL v=$v"; cat slb_$v.err; exit 1; }
  rm -f slb_$v.err
done
for v in $VARS; do
  echo "=== VAR $v (PF=$PF) ==="
  taskset -c "$pin" ./slb_$v "${1:-4000}"
done
