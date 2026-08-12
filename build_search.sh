#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# build_search.sh <memcpy|memmove|memset|memcmp|memchr> "<dist list>" "<shape list>"
# Generates configs.inc, compiles every variant, links ./search_<fn>.
# Run on the target alpha box.
set -e
fn="$1"; dists="${2:-2 4 6 8 12}"; shapes="${3:-64 128 256}"
# $CC and $objs are deliberately unquoted where they are used below: both hold
# lists of words that have to split (compiler + flags, and the object list).
CC="${CC:-cc} -O2 -mcpu=ev6"

# KIND, kernel source, and the prefetch grids per function.
# src/dst sets: 0 none 1 read 2 mod 3 modEN 4 wh64 5 wh64en (wh64* dest-only).
case "$fn" in
  memcpy)  KIND=0; SRC="memcpy_param.S";  srcset="0 1 2 3"; dstset="0 1 2 3 4 5";;
  memmove) KIND=0; SRC="memmove_param.S"; srcset="0 1 2 3"; dstset="0 1 2 3 4 5";;
  memset)  KIND=1; SRC="memset_param.S";  srcset="0";       dstset="0 1 2 3 4 5";;
  memcmp)  KIND=2; SRC="memcmp_param.S";  srcset="0 1 2 3"; dstset="0";;
  memchr)  KIND=3; SRC="memchr_param.S";  srcset="0 1 2 3"; dstset="0";;
  *) echo "unknown fn: $fn" >&2; exit 1;;
esac

# per-fn build dir keeps memcpy/memset artifacts from colliding
bd="build_$fn"; rm -rf "$bd"; mkdir "$bd"
inc="$bd/configs.inc"
: > "$inc"
objs=""
for s in $srcset; do
  for d in $dstset; do
    for p in $dists; do
      for b in $shapes; do
        name="v_s${s}_d${d}_p${p}_b${b}"
        o="$bd/$name.o"
        if [ "$fn" = memset ]; then
          # shellcheck disable=SC2086
          $CC "-DFN=$name" "-DDST_PF=$d" "-DDIST=$p" "-DSHAPE=$b" -c "$SRC" -o "$o"
        else
          # shellcheck disable=SC2086
          $CC "-DFN=$name" "-DSRC_PF=$s" "-DDST_PF=$d" "-DDIST=$p" "-DSHAPE=$b" \
              -c "$SRC" -o "$o"
        fi
        echo "CFG($name, $s, $d, $p, $b)" >> "$inc"
        objs="$objs $o"
      done
    done
  done
done

# shellcheck disable=SC2086
$CC "-DKIND=$KIND" -DCONFIGS_FILE="\"$inc\"" -c driver.c -o "$bd/driver.o"
# shellcheck disable=SC2086
$CC "$bd/driver.o" $objs -o "search_$fn"
echo "built search_$fn ($(wc -l < "$inc") configs)"
