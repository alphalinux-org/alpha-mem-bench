#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# cmp_mc.sh <benchA> <benchB> [iters]  -- side by side, two perf passes:
#   pass1 r1,r4 = cycles, mbox replays   (these pair on the EV67 PMU)
#   pass2 r2,r3 = retired instr, Bcache miss / long-latency probes
# Pinned to the last online CPU (uniprocessor boxes have no core 1).  Run via
# sudo (PMU).  cols: c/call, mbox, bcache, IPC.
pin=$(( $(getconf _NPROCESSORS_ONLN) - 1 ))
A="$1"; B="$2"; iters="${3:-2000000}"

run() {  # $1 bin $2 size $3 align $4 iters -> "c/call mbox bcache IPC"
  o1=$(taskset -c "$pin" perf stat -e r1,r4 -- ./"$1" "$2" "$3" "$4" 2>&1)
  o2=$(taskset -c "$pin" perf stat -e r2,r3 -- ./"$1" "$2" "$3" "$4" 2>&1)
  r1=$(echo "$o1" | awk '/r1/{gsub(",","",$1);print $1}')
  r4=$(echo "$o1" | awk '/r4/{gsub(",","",$1);print $1}')
  r2=$(echo "$o2" | awk '/r2/{gsub(",","",$1);print $1}')
  r3=$(echo "$o2" | awk '/r3/{gsub(",","",$1);print $1}')
  awk "BEGIN{printf \"%8.1f %11d %9d %5.2f\", \
    ($4>0?$r1/$4:0), $r4, $r3, ($r1>0?$r2/$r1:0)}"
}

printf "%-7s %-3s | %-38s | %-38s\n" size al "A=$A" "B=$B"
printf "%-7s %-3s | %8s %11s %9s %5s | %8s %11s %9s %5s\n" \
  "" "" c/call mbox bcache IPC c/call mbox bcache IPC
# A/B at natural alignment only; run.sh is the script that sweeps alignment.
align=0
for size in 64 128 256 512 1024 4096 16384 65536 262144; do
  it=$iters
  [ "$size" -ge 4096 ]   && it=$((iters/16))
  [ "$size" -ge 65536 ]  && it=$((iters/128))
  a=$(run "$A" "$size" "$align" "$it")
  b=$(run "$B" "$size" "$align" "$it")
  printf "%-7s %-3s | %s | %s\n" "$size" "$align" "$a" "$b"
done
