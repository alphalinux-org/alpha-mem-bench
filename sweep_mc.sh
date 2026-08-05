#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# sweep_mc.sh "<size list>" <iters> <bin1> <bin2> ...
# Pinned to the last online CPU (uniprocessor boxes have no core 1).
# Prints cyc/call per bin per size. Run via sudo.
pin=$(( $(getconf _NPROCESSORS_ONLN) - 1 ))
sizes="$1"; iters="$2"; shift 2
bins="$@"
printf "%-8s" "size"
for b in $bins; do printf " %14s" "$b"; done; printf "\n"
for size in $sizes; do
  it=$iters
  [ "$size" -ge 4096 ]  && it=$((iters/16))
  [ "$size" -ge 65536 ] && it=$((iters/128))
  printf "%-8s" "$size"
  for b in $bins; do
    out=$(taskset -c "$pin" perf stat -e r1 -- ./"$b" "$size" 0 "$it" 2>&1)
    r1=$(echo "$out" | awk '/r1/{gsub(",","",$1);print $1}')
    awk "BEGIN{printf \" %14.1f\", ($it>0?$r1/$it:0)}"
  done
  printf "\n"
done
