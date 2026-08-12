#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# strlen_run.sh [reps]
# Builds every strlen variant and runs each one, pinned to the last online CPU
# (uniprocessor boxes have no core 1).  Prints a per-variant CSV.
set -e
# $CC is deliberately unquoted where it is used below: it holds the compiler
# plus flags and has to word-split.
CC="${CC:-gcc} -O2 -mcpu=ev67"
PF="${PF:-256}"
VARS="${VARS:-0 1 2 3 4 5 6}"
pin=$(( $(getconf _NPROCESSORS_ONLN) - 1 ))
for v in $VARS; do
  # shellcheck disable=SC2086
  $CC "-DVAR=$v" "-DPF=$PF" strlen_var.S strlen_bench.c -o "slb_$v" 2>"slb_$v.err" || {
    echo "BUILD FAIL v=$v"; cat "slb_$v.err"; exit 1; }
  rm -f "slb_$v.err"
done
# A variant that reads past the terminating null dies in the guard test.  Report
# it and keep going rather than letting set -e end the whole sweep.
for v in $VARS; do
  echo "=== VAR $v (PF=$PF) ==="
  rc=0
  taskset -c "$pin" "./slb_$v" "${1:-4000}" || rc=$?
  [ "$rc" -eq 0 ] ||
    echo "VAR $v FAILED (exit $rc) -- see the page-safety note in strlen_var.S"
done
