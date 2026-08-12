#!/bin/sh
# SPDX-License-Identifier: LGPL-2.1-or-later
# search.sh <memcpy|memset> ["sizes"] ["aligns"] ["dists"] ["shapes"]
# Builds the variant sweep, runs it across size/align x hot/cold (pinned to
# the last online core), writes results_<fn>.csv, and prints the ranking.
# Run on target.
set -e
fn="$1"
sizes="${2:-256 1024 4096 16384 65536 262144}"
aligns="${3:-0}"
dists="${4:-2 4 6 8 12}"
shapes="${5:-64 128 256}"

sh build_search.sh "$fn" "$dists" "$shapes"

# Pin to the last online CPU (uniprocessor boxes have no core 1).
pin=$(( $(getconf _NPROCESSORS_ONLN) - 1 ))

cpu=$(awk -F: '/cpu model/{gsub(/ /,"",$2);print $2;exit}' /proc/cpuinfo)
echo "# CPU=$cpu fn=$fn dists=[$dists] shapes=[$shapes]"

csv="results_$fn.csv"
echo "fn,src,dst,dist,shape,mode,size,align,cyc_per_call" > "$csv"
for mode in hot cold; do
  for size in $sizes; do
    for al in $aligns; do
      taskset -c "$pin" "./search_$fn" "$mode" "$size" "$al" >> "$csv"
    done
  done
done

# CSV cols: 1fn 2src 3dst 4dist 5shape 6mode 7size 8align 9cyc
echo "=== per-scenario winners (best non-libc vs libc) ==="
awk -F, 'NR>1{
  key=$6"\t"$7"\t"$8;
  if($1=="libc"){lib[key]=$9; next}
  cfg=$2"/"$3" d"$4" b"$5;
  if(!(key in best)||$9<bestv[key]){best[key]=cfg; bestv[key]=$9}
}
END{
  printf "%-5s %-8s %-3s | %-24s %10s %10s %7s\n","mode","size","al","best config","best c/c","libc c/c","speedup";
  n=asorti(best,k);
  for(i=1;i<=n;i++){split(k[i],f,"\t");
    sp=(bestv[k[i]]>0?lib[k[i]]/bestv[k[i]]:0);
    printf "%-5s %-8s %-3s | %-24s %10.1f %10.1f %6.2fx\n",f[1],f[2],f[3],best[k[i]],bestv[k[i]],lib[k[i]],sp}
}' "$csv"

echo "=== overall ranking (geomean of cyc/call relative to libc, lower=better) ==="
for m in hot cold; do
  echo "-- $m --"
  awk -F, -v M=$m 'NR>1 && $6==M{
    key=$7"\t"$8;
    if($1=="libc"){lib[key]=$9; next}
    cfg=$2"/"$3" d"$4" b"$5;
    rows[cfg","key]=$9; cfgs[cfg]=1; keys[key]=1
  }
  END{
    for(c in cfgs){s=0;n=0;for(k in keys){r=rows[c","k];l=lib[k];
      if(r>0&&l>0){s+=log(r/l);n++}}
      if(n>0){g[c]=exp(s/n)}}
    n=asorti(g,byname); m=0;
    for(i=1;i<=n;i++){order[++m]=byname[i]}
    for(i=1;i<=m;i++)for(j=i+1;j<=m;j++)if(g[order[j]]<g[order[i]]){t=order[i];order[i]=order[j];order[j]=t}
    for(i=1;i<=(m<8?m:8);i++)printf "  %6.3f  %s\n",g[order[i]],order[i]
  }' "$csv"
done
