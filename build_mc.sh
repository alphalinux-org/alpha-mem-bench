#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# build_mc.sh <name> <harness_mc.c|harness_mc_cold.c> [cc defines for the kernel]
# Builds a memcpy bench binary (bench_<name>) from memcpy_param.S, fixing the
# function symbol to memcpy_test (what the harnesses/verifier call).
#   e.g. build_mc.sh base  harness_mc.c                                # defaults
#        build_mc.sh tuned harness_mc_cold.c -DSRC_PF=2 -DDST_PF=3 -DDIST=8 -DSHAPE=128
set -e
name="$1"; harness="$2"; shift 2
CC="${CC:-cc}"
$CC -O2 -mcpu=ev6 -c "$harness" -o h_$name.o
$CC -O2 -mcpu=ev6 -DFN=memcpy_test "$@" -c memcpy_param.S -o mc_$name.o
$CC h_$name.o mc_$name.o -o bench_$name
echo "built bench_$name"
