#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# run.sh <bench_binary> [iters]
# Sweeps sizes/aligns, two perf passes per config (EV67 PMU pairs only 2 events):
#   pass1 r1,r4 = cycles, mbox replays
#   pass2 r2,r3 = retired instr, Bcache miss / long-latency probes
# Pinned to the last online CPU (uniprocessor boxes have no core 1).  Must run
# via sudo (PMU has CAP_NO_EXCLUDE -> no :u modifier).
pin=$(( $(getconf _NPROCESSORS_ONLN) - 1 ))
bin="$1"
iters="${2:-2000000}"
printf "%-7s %-5s %9s %14s %9s %10s %5s\n" \
  size align cyc/call cycles mbox bcache IPC
for size in 8 15 16 32 64 65 128 256 512 1024 4096 16384 65536; do
  for align in 0 1; do
    it=$iters
    [ "$size" -ge 4096 ] && it=$((iters/16))
    [ "$size" -ge 65536 ] && it=$((iters/128))
    o1=$(taskset -c "$pin" perf stat -e r1,r4 -- ./"$bin" "$size" "$align" "$it" 2>&1)
    o2=$(taskset -c "$pin" perf stat -e r2,r3 -- ./"$bin" "$size" "$align" "$it" 2>&1)
    r1=$(echo "$o1" | awk '/r1/{gsub(",","",$1);print $1}')
    r4=$(echo "$o1" | awk '/r4/{gsub(",","",$1);print $1}')
    r2=$(echo "$o2" | awk '/r2/{gsub(",","",$1);print $1}')
    r3=$(echo "$o2" | awk '/r3/{gsub(",","",$1);print $1}')
    awk "BEGIN{printf \"%-7s %-5s %9.1f %14d %9d %10d %5.2f\n\", \
      \"$size\", \"$align\", ($it>0?$r1/$it:0), $r1, $r4, $r3, ($r1>0?$r2/$r1:0)}"
  done
done
