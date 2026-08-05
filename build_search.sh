#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# build_search.sh <memcpy|memset> "<dist list>" "<shape list>"
# Generates configs.inc, compiles every variant, links ./search_<fn>.
# Run on the target alpha box.
set -e
fn="$1"; dists="${2:-2 4 6 8 12}"; shapes="${3:-64 128 256}"
CC="cc -O2 -mcpu=ev6"

if [ "$fn" = memcpy ]; then
	KIND=0; SRC="memcpy_param.S"; srcset="0 1 2 3"
else
	KIND=1; SRC="memset_param.S"; srcset="0"
fi
dstset="0 1 2 3 4 5"   # none read mod modEN wh64 wh64en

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
        if [ "$fn" = memcpy ]; then
          $CC -DFN=$name -DSRC_PF=$s -DDST_PF=$d -DDIST=$p -DSHAPE=$b -c "$SRC" -o "$o"
        else
          $CC -DFN=$name -DDST_PF=$d -DDIST=$p -DSHAPE=$b -c "$SRC" -o "$o"
        fi
        echo "CFG($name, $s, $d, $p, $b)" >> "$inc"
        objs="$objs $o"
      done
    done
  done
done

$CC -DKIND=$KIND -DCONFIGS_FILE="\"$inc\"" -c driver.c -o "$bd/driver.o"
$CC "$bd/driver.o" $objs -o search_$fn
echo "built search_$fn ($(wc -l < "$inc") configs)"
