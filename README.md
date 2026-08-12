# alpha-mem-bench

Tooling to find and validate optimal `memcpy`, `memmove`, `memset`, `memcmp` and
`memchr` implementations on Alpha (21264 / 21364, i.e. EV6 / EV7). Two
complementary tools:

1. **Parameter search** — sweeps prefetch type, distance, and loop block size;
   self-times every config with `rpcc`; ranks them per CPU. Use it to *find* the
   best configuration on whatever box you run it on.
2. **Perf-counter bench** — A/B and sweep scripts that run a chosen binary under
   `perf` and report cyc/call, **Mbox replays**, **Bcache misses**, and **IPC**.
   Use it to *explain* a result at the microarchitecture level.

Everything builds from one parametrized kernel per function, driven by `pf.h`,
so the search and the bench tools exercise identical code.

## Bringing up a CPU nobody has tuned yet

The short version: verify, search coarsely, narrow the grid, confirm the winner,
write down what the box said. Everything below runs on the target machine unless
it says otherwise.

If you want to hand the box a single command and come back later:

    make collect

That records what the machine is, runs the correctness gate, then sweeps all
five functions and the strlen variants serially, keeping every CSV and log in
`data-<host>-<date>/`. It is hours of work on old hardware, and it does not
choose a winner for you; the steps below are the same thing done deliberately,
which is what you want when you are narrowing in on a config. `make help` lists
the individual targets. The sweeps themselves live in the shell scripts, and
the steps below name the scripts directly since that is where the options are.

**Step 0 — check the box.** All the scripts need `cc` (or `$CC`), `taskset` and
a shell; the perf-counter tools additionally need `perf` and `sudo`. Linux only wires up
the Alpha PMU on EV67 and later; on an earlier part `perf` will build and run
but has no events, so only the parameter search and
the quick prod-vs-libc timers apply there. Note the CPU model, since it is what
the results are about:

    awk -F: '/cpu model/{print $2}' /proc/cpuinfo

The build scripts pass `-O2 -mcpu=ev6`. That is a scheduling choice, not an ISA
one, and it is what glibc builds with; leave it alone unless you specifically
want to measure a different schedule, in which case edit `CC=` in
`build_search.sh` (and `build_mc.sh` / `build_ms.sh`).

**Step 1 — correctness before timing.** A config that computes the wrong answer
can look fast. The alignment paths are where the bugs live, so exercise them
somewhere fast first, under `qemu-alpha` on an x86 box (see §3), then gate the
whole grid on the target:

    sh build_search.sh memcpy
    taskset -c "$(($(getconf _NPROCESSORS_ONLN) - 1))" ./search_memcpy verify

**Step 2 — coarse search, one function at a time.** Start with the default grid.
It builds every prefetch × distance × shape combination and sweeps size × align
in both hot and cold modes:

    sh search.sh memcpy
    sh search.sh memset

Do the functions **serially**. Never run two of these at once, even on a
multiprocessor box: the memory controller is shared and the numbers silently
converge (see the caveats below). A full default sweep is minutes to tens of
minutes per function on old hardware; `sh search.sh memcpy "4096 65536"` gives a
faster first look.

**Step 3 — read the ranking.** `search.sh` prints per-scenario winners and an
overall geomean ranking for hot and cold, and leaves `results_<fn>.csv` behind.
The two rankings usually disagree, and that is the real result: hot workloads
reward large blocks and little prefetch, cold ones reward prefetch at a distance.
What you are looking for is which *prefetch type* and which *distance* win cold,
because those are the axes that vary between Alpha generations.

**Step 4 — narrow and re-run.** Take the winning neighborhood and re-sweep it
with more sizes and both alignments, so the choice is not resting on one point:

    sh search.sh memcpy "256 1024 4096 16384 65536 262144" "0 1 3" "6 8 10 12" "64 128"

If the winner moves around between runs of the same grid, the difference is
noise and either config is fine. Prefer the simpler one (less prefetch, smaller
block) when they tie.

**Step 5 — explain it, if the box has a PMU.** Build the winner and its nearest
rival as standalone binaries and compare them under the counters. This is what
distinguishes "the prefetch is hiding misses" from "the loop just got cheaper":

    sh build_mc.sh tuned harness_mc_cold.c -DSRC_PF=2 -DDST_PF=3 -DDIST=8 -DSHAPE=128
    sh build_mc.sh base  harness_mc_cold.c -DSRC_PF=0 -DDST_PF=0 -DDIST=8 -DSHAPE=64
    sudo sh cmp_mc.sh bench_base bench_tuned

A good cold config shows `bcache` (long-latency probes) collapsing without
`mbox` (store-stream replays) blowing up. A config that trades one for the other
is the `wh64`-too-close failure mode described in the findings.

For `memmove`, `memcmp` and `memchr` there is no perf harness; use the
prod-vs-libc timers instead, which take `size iters`:

    cc -O2 -mcpu=ev6 -DFN=memcmp_test -DSRC_PF=2 -DDIST=8 -DSHAPE=128 \
       -c memcmp_param.S -o k.o && cc bench_cmp.c k.o -o b
    taskset -c "$(($(getconf _NPROCESSORS_ONLN) - 1))" ./b 65536 4000

**Step 6 — sanity-check against the system libc.** Every ranking includes the
box's own libc as a baseline row. If the best config only ties libc, the honest
answer is that this CPU does not need a new kernel; that is a result worth
recording too (see the strncmp and strlen sections below for what that looks
like written up).

**Step 7 — write it down.** Add a subsection to *Findings so far* with the CPU
model and clock, the winning config for hot and cold, and the ratio against
libc. The numbers are only meaningful attached to a specific part.

## Parametrized kernels

| kernel | function | notes |
|--------|----------|-------|
| `memcpy_param.S`  | `memcpy`  | source + destination prefetch |
| `memcpy_param.S`  | `mempcpy` | same kernel with `-DUSE_AS_MEMPCPY`; returns dest + n |
| `memmove_param.S` | `memmove` | direction dispatch; forward path is the memcpy bulk loop, backward path is a byte loop for overlap |
| `memset_param.S`  | `memset`  | destination prefetch only |
| `memcmp_param.S`  | `memcmp`  | dual read stream, xor-accumulate per block, byte locate on mismatch |
| `memchr_param.S`  | `memchr`  | single read stream, SWAR zero-byte test, byte locate on hit |

Each emits one function (name from `-DFN=`) with a 64-byte-aligned unrolled loop
controlled by:

| define | meaning | values |
|--------|---------|--------|
| `SRC_PF` | source prefetch (read streams) | `0` none `1` read `2` mod `3` modEN |
| `DST_PF` | dest prefetch (memcpy/memmove/memset) | `0`-`3` as above, `4` wh64 `5` wh64en |
| `DIST`   | prefetch distance, in 64B lines | e.g. 4, 8, 12 |
| `SHAPE`  | bytes copied/set per loop iteration | 64, 128, 256 |

Prefetch hints (`pf.h`): read=`ldl $31` (ReadBlk), mod=`lds $f31` (ReadBlkMod,
modify intent), modEN=`ldt $f31` (modify, evict-next), wh64/wh64en=write hints
(dest only, auto-clamped near the buffer end). read/mod/modEN are reads only and
safe to issue past the end of the region. `SHAPE` holds prefetch density constant
(one prefetch per 64B line) so it isolates loop-overhead amortization; manual
software-pipelining is not an axis (21264/21364 are out-of-order).

## 1. Parameter search

    sh search.sh memcpy                                   # default grid
    sh search.sh memmove
    sh search.sh memset
    sh search.sh memcmp
    sh search.sh memchr
    sh search.sh memcpy "1024 65536" "0 1" "4 8 12" "64 128"   # sizes/aligns/dists/shapes

Builds every variant, sweeps size/align × hot/cold, writes `results_<fn>.csv`,
and prints per-scenario winners plus an overall geomean ranking for hot and
cold, labeled with the detected CPU. Config labels read `src/dst dN bS` =
prefetch types, distance N lines, block S bytes.

The sweep pins itself to the last online CPU. Uniprocessor boxes have no core 1,
so a fixed `taskset -c 1` fails outright there.

Correctness gate (verifies every config vs libc):

    taskset -c "$(($(getconf _NPROCESSORS_ONLN) - 1))" ./search_memcpy verify

Files: `driver.c` (self-timer, `rpcc`, modes verify/hot/cold), `build_search.sh`
(generates `configs.inc`, compiles all variants into one binary), `search.sh`.

## 2. Perf-counter bench

Build a single binary at a chosen config, then measure it:

    sh build_mc.sh tuned harness_mc_cold.c -DSRC_PF=2 -DDST_PF=3 -DDIST=8 -DSHAPE=128
    CC=alpha-linux-gnu-gcc sh build_mc.sh tuned harness_mc_cold.c ...   # or cross-build
    sudo sh cmp_mc.sh bench_base bench_tuned          # A/B, both counter passes
    sudo sh run.sh   bench_tuned                      # single-binary sweep

The EV67 PMU has only 2 counters and a 2-bit select, so events co-schedule in
fixed pairs. The scripts therefore make **two passes**:

    perf -e r1,r4   # cycles, Mbox replay traps
    perf -e r2,r3   # retired instructions, Bcache miss / long-latency probes

reporting cyc/call, mbox, bcache, IPC. (`r3` directly shows whether prefetch is
hiding misses; mbox shows store-stream replays from wh64.)

memcpy harnesses: `harness_mc.c` (hot), `harness_mc_cold.c` (cold, walks >> L2).
memset harnesses: `harness_ms.c`, `harness_ms_cold.c`. Build helpers `build_mc.sh`
/ `build_ms.sh` fix the symbol to `memcpy_test` / `memset_test`.

memmove, memcmp and memchr have no perf-counter harness; use the quick
prod-vs-libc timers `bench_mm.c`, `bench_cmp.c` and `bench_chr.c` instead, or
run them through the parameter search.

## 3. Standalone correctness checks

Each function has a verifier that links against one kernel build and compares it
to libc over many sizes and alignments:

| verifier | checks |
|----------|--------|
| `verify_mc.c`         | `memcpy_test` |
| `verify_mp.c`         | `mempcpy_test`, bytes copied and the returned dest + n |
| `verify_ms.c`         | `memset_test` |
| `verify_mm_overlap.c` | `memmove_test`, including overlap and the backward path |
| `verify_cmp.c`        | `memcmp_test` |
| `verify_chr.c`        | `memchr_test` |

The Makefile builds and runs all six at a chosen config:

    make verify                                   # defaults
    make verify SRC_PF=2 DST_PF=3 DIST=8 SHAPE=128
    make verify-mc                                # one of mc mp ms mm cmp chr

or by hand, which is the same thing:

    cc -O2 -mcpu=ev6 -DFN=memcpy_test -DSRC_PF=2 -DDST_PF=3 -DDIST=8 -DSHAPE=128 \
       -c memcpy_param.S -o k.o && cc verify_mc.c k.o -o v && ./v

These are worth running under `qemu-alpha` on a fast machine as well as on real
hardware. Emulation says nothing about timing, but it exercises far more
size/alignment combinations per minute than an EV7 does, which is what
correctness bugs in the alignment paths need:

    make verify CC=alpha-linux-gnu-gcc CFLAGS="-O2 -mcpu=ev6 -static" RUN=qemu-alpha

## 4. Is the assembly still worth it?

`cmp_str.py` answers that for the glibc string functions, by comparing the
benchtests JSON from two builds of the same tree — one with the Alpha assembly,
one with it removed:

    make bench BENCHSET=string-benchset
    cp benchtests/bench-<fn>.out ~/benchres/asm-<fn>.json   # from the asm build
    cp benchtests/bench-<fn>.out ~/benchres/gen-<fn>.json   # from the generic build
    python3 cmp_str.py                # median gen/asm ratio + verdict per function
    python3 cmp_str.py -d             # also dump the per-case timings

Ratios are gen/asm, so above 1 means the assembly is faster. The verdict column
calls a function `DROP-ok` when the assembly is within noise of generic C
everywhere, which is the case worth acting on: deleting it.

## Notes / caveats

- Timing via `rpcc` (32-bit cycle counter), min over reps; always pinned to one
  CPU.
- **Never run two mem benchmarks at once, even on different cores** — the on-chip
  memory controller is shared; the tell is inflated/equalized cyc/call.
- cyc/call is relative to the box's system libc; compare ratios, not absolutes.
- The EV67 PMU's ProfileMe mode (per-instruction PC/trap/mispredict/miss capture)
  is *not* supported by Linux perf — aggregate counters only.

## Findings so far

### memcpy / memset (EV7 / AlphaServer, 1.3GHz)

- **Hot:** light or no prefetch + large block (`b256` memcpy, `b128` memset) —
  loop-overhead amortization dominates when data is resident.
- **Cold:** `mod`/`modEN` (and `wh64en` for dest) at distance 8-12, block
  `b64`-`b128` — prefetch cuts long-latency Bcache misses ~90-96%.
- `wh64` issued only one line ahead (the old glibc/kernel loop) is the bad case
  on EV7: it generates the Mbox replays without hiding the misses.

### strncmp: assembly is not worth it (EV68AL / UP1500, 796MHz)

Measured with `bench_strncmp.c` against the system libc, 116 length ×
alignment × stop-condition points. Median ratio **0.95**, and **0.81** at
lengths ≥ 1023 — the assembly loses exactly where a string routine should win.
It leads only at 1-3 byte strings, which is call overhead, not the loop.

The reason is that there is nothing left to win: glibc's *generic*
`string/strncmp.c` is already word-at-a-time (`strncmp_aligned_loop`,
`strncmp_unaligned_loop`, `has_zero`, `index_first_zero_ne`), and on Alpha the
compiler turns those into `cmpbge` and `cttz` — the same instructions the
assembly uses. Disassembling the installed libc shows the same algorithm.
`strncmp_std.S` is kept as the record of that measurement.

### strlen: unrolling helps only long strings, and not safely

Against VAR 0 (the current glibc assembly), on the same box:

| variant | median | len ≥ 1023 | len ≤ 64 |
|---------|--------|-----------|----------|
| VAR 1 (2x unroll, page-safe) | 0.97 | **1.32** | **0.84** |
| VAR 3 (prefetch only)        | 1.01 | 1.00      | 1.00     |
| VAR 4 (2x unroll + prefetch) | 1.00 | 1.31      | 0.84     |

Prefetch alone does nothing. Unrolling buys ~32% on long strings and gives back
~16% on short ones, which is the case that dominates real strlen calls. The
wider VAR 2/5/6 loops that might have paid for that are page-unsafe (see the
note in `strlen_var.S`) and segfault in the guard test.

## Licensing

LGPL-2.1-or-later, the same license as the GNU C Library; see `LICENSE`. Files
carry an `SPDX-License-Identifier` tag rather than a full notice.

Matching glibc is deliberate: the kernels here exist to end up in glibc, and a
routine that measures well should be submittable upstream without a licensing
conversation first. Files taken from glibc keep their full original notice.
