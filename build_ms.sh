#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# build_ms.sh <name> <harness_ms.c|harness_ms_cold.c> [cc defines for the kernel]
# Builds a memset bench binary (bench_<name>) from memset_param.S, fixing the
# function symbol to memset_test (what the harnesses/verifier call).
#   e.g. build_ms.sh base  harness_ms.c                                # defaults
#        build_ms.sh tuned harness_ms_cold.c -DDST_PF=3 -DDIST=8 -DSHAPE=128
set -e
name="$1"; harness="$2"; shift 2
CC="${CC:-cc}"
# $CC is deliberately unquoted throughout: it may carry flags or a launcher
# (e.g. CC="ccache alpha-linux-gnu-gcc") and has to word-split.
# shellcheck disable=SC2086
$CC -O2 -mcpu=ev6 -c "$harness" -o "h_$name.o"
# shellcheck disable=SC2086
$CC -O2 -mcpu=ev6 -DFN=memset_test "$@" -c memset_param.S -o "ms_$name.o"
# shellcheck disable=SC2086
$CC "h_$name.o" "ms_$name.o" -o "bench_$name"
echo "built bench_$name"
