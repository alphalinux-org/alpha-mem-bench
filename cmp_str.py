#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-2.1-or-later
"""Compare the Alpha assembly string functions against the generic C ones.

Reads the glibc benchtests JSON produced by two builds of the same tree, one
with the assembly implementations and one with them removed:

    make bench BENCHSET=string-benchset
    cp benchtests/bench-<fn>.out ~/benchres/asm-<fn>.json     # asm build
    cp benchtests/bench-<fn>.out ~/benchres/gen-<fn>.json     # generic build

timings[0] is whichever implementation the build actually selected.  The ratio
reported is gen/asm, so a value above 1 means the assembly is faster.
"""
import argparse
import json
import os
import statistics
import sys

FNS = "strlen strcmp strchr strrchr strcat strncat stpcpy stpncpy strcpy strncpy".split()

# Ratio band within which the two implementations are called equivalent.  A 2%
# spread is about the run-to-run noise of these benchtests on EV7.
NOISE = 1.02
# Ratio above which the assembly is worth keeping.
WORTH_KEEPING = 1.05
# Lengths at or above this are where the implementation choice actually shows.
BIG = 256


def load(resdir, tag, fn):
    """Return {parameter-tuple: time} for one benchtest result file."""
    path = os.path.join(resdir, f"{tag}-{fn}.json")
    with open(path) as f:
        data = json.load(f)
    fobj = next(iter(data["functions"].values()))
    out = {}
    for r in fobj["results"]:
        key = tuple(sorted((k, v) for k, v in r.items() if k != "timings"))
        out[key] = r["timings"][0]
    return out


def length_of(key):
    d = dict(key)
    return d.get("length", d.get("len", 0))


def verdict(med, bigmed):
    """Classify one function from its median ratios."""
    big = bigmed if bigmed == bigmed else None  # NaN means no large cases
    if med > WORTH_KEEPING or (big is not None and big > WORTH_KEEPING):
        return "KEEP asm"
    if med < NOISE and (big is None or big < NOISE):
        return "DROP-ok"
    return "marginal"


def report(resdir, detail):
    summary = {}
    for fn in FNS:
        try:
            asm = load(resdir, "asm", fn)
            gen = load(resdir, "gen", fn)
        except FileNotFoundError as e:
            print(f"{fn:9} MISSING {e.filename}")
            continue

        keys = sorted((k for k in asm if k in gen), key=length_of)
        ratios = [gen[k] / asm[k] for k in keys if asm[k] > 0]
        big = [gen[k] / asm[k] for k in keys if asm[k] > 0 and length_of(k) >= BIG]
        if not ratios:
            print(f"{fn:9} no common keys")
            continue
        summary[fn] = (
            statistics.median(ratios),
            statistics.median(big) if big else float("nan"),
            len(ratios),
        )

        if detail:
            largest = [k for k in keys if length_of(k) >= 1024] or keys[-6:]
            print(f"\n=== {fn} (largest cases) ===")
            print(f"  {'params':40} {'asm':>10} {'gen':>10} {'g/a':>6}")
            for k in [k for k in largest if asm[k] > 0][:8]:
                print(
                    f"  {str(dict(k)):40} {asm[k]:10.2f} {gen[k]:10.2f}"
                    f" {gen[k] / asm[k]:6.3f}"
                )

    print(f"\n{'fn':9} {'medR_all':>9} {'medR_big(n>=%d)' % BIG:>16} {'npts':>5}  verdict")
    for fn in FNS:
        if fn not in summary:
            continue
        med, bigmed, n = summary[fn]
        bs = f"{bigmed:16.3f}" if bigmed == bigmed else f"{'-':>16}"
        print(f"{fn:9} {med:9.3f} {bs} {n:5d}  {verdict(med, bigmed)}")


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument(
        "resdir",
        nargs="?",
        default=os.environ.get("BENCHRES", os.path.expanduser("~/benchres")),
        help="directory holding asm-<fn>.json and gen-<fn>.json",
    )
    p.add_argument(
        "-d",
        "--detail",
        action="store_true",
        help="also dump the per-case timings for the largest lengths",
    )
    args = p.parse_args()
    if not os.path.isdir(args.resdir):
        sys.exit(f"no such directory: {args.resdir}")
    report(args.resdir, args.detail)


if __name__ == "__main__":
    main()
