# SPDX-License-Identifier: LGPL-2.1-or-later
#
# Thin wrappers around the scripts and the one-off compile lines in the README.
# The parameter search and the perf-counter sweeps still live in the shell
# scripts; this only saves you retyping the build commands.  "make help" lists
# the targets.
#
# Knobs:
#   CC=            compiler (default cc; set a cross gcc to build off-target)
#   CFLAGS=        default -O2 -mcpu=ev6, the schedule glibc builds with
#   RUN=           prefix for running the binaries, e.g. RUN=qemu-alpha
#   SRC_PF= DST_PF= DIST= SHAPE=   the config the verifiers/timers are built at

CC     ?= cc
CFLAGS ?= -O2 -mcpu=ev6
RUN    ?=

SRC_PF ?= 2
DST_PF ?= 3
DIST   ?= 8
SHAPE  ?= 128

# Timing runs pin to the last online CPU; uniprocessor boxes have no core 1.
PIN = taskset -c $$(( $$(getconf _NPROCESSORS_ONLN) - 1 ))

CFG_COPY = -DSRC_PF=$(SRC_PF) -DDST_PF=$(DST_PF) -DDIST=$(DIST) -DSHAPE=$(SHAPE)
CFG_SET  = -DDST_PF=$(DST_PF) -DDIST=$(DIST) -DSHAPE=$(SHAPE)
CFG_READ = -DSRC_PF=$(SRC_PF) -DDIST=$(DIST) -DSHAPE=$(SHAPE)

VERIFIERS = v_mc v_mp v_ms v_mm v_cmp v_chr
TIMERS    = t_mm t_cmp t_chr

.PHONY: help lint verify $(addprefix verify-,mc mp ms mm cmp chr) \
	bench search strlen clean

help:
	@echo 'make lint                    shellcheck every script'
	@echo 'make verify                  build + run all six verifiers vs libc'
	@echo 'make verify-mc               just one (mc mp ms mm cmp chr)'
	@echo 'make bench                   quick prod-vs-libc timers (memmove/memcmp/memchr)'
	@echo 'make search FN=memcpy        parameter search for one function'
	@echo 'make strlen                  strlen variant sweep'
	@echo 'make clean'
	@echo
	@echo 'Config built into the verifiers and timers:'
	@echo '  SRC_PF=$(SRC_PF) DST_PF=$(DST_PF) DIST=$(DIST) SHAPE=$(SHAPE)'
	@echo 'Cross-build and run under emulation with:'
	@echo '  make verify CC=alpha-linux-gnu-gcc CFLAGS="-O2 -mcpu=ev6 -static" RUN=qemu-alpha'

lint:
	shellcheck -s sh *.sh

# --- correctness ------------------------------------------------------------
# One kernel object per verifier so the -DFN= symbol matches what it calls.

k_mc.o: memcpy_param.S
	$(CC) $(CFLAGS) -DFN=memcpy_test $(CFG_COPY) -c $< -o $@
k_mp.o: memcpy_param.S
	$(CC) $(CFLAGS) -DFN=mempcpy_test -DUSE_AS_MEMPCPY $(CFG_COPY) -c $< -o $@
k_ms.o: memset_param.S
	$(CC) $(CFLAGS) -DFN=memset_test $(CFG_SET) -c $< -o $@
k_mm.o: memmove_param.S
	$(CC) $(CFLAGS) -DFN=memmove_test $(CFG_COPY) -c $< -o $@
k_cmp.o: memcmp_param.S
	$(CC) $(CFLAGS) -DFN=memcmp_test $(CFG_READ) -c $< -o $@
k_chr.o: memchr_param.S
	$(CC) $(CFLAGS) -DFN=memchr_test $(CFG_READ) -c $< -o $@

v_mc:  verify_mc.c k_mc.o
	$(CC) $(CFLAGS) $^ -o $@
v_mp:  verify_mp.c k_mp.o
	$(CC) $(CFLAGS) $^ -o $@
v_ms:  verify_ms.c k_ms.o
	$(CC) $(CFLAGS) $^ -o $@
v_mm:  verify_mm_overlap.c k_mm.o
	$(CC) $(CFLAGS) $^ -o $@
v_cmp: verify_cmp.c k_cmp.o
	$(CC) $(CFLAGS) $^ -o $@
v_chr: verify_chr.c k_chr.o
	$(CC) $(CFLAGS) $^ -o $@

verify: $(VERIFIERS)
	@for v in $(VERIFIERS); do echo "=== $$v ==="; $(RUN) ./$$v || exit 1; done

verify-mc:  v_mc  ; $(RUN) ./$<
verify-mp:  v_mp  ; $(RUN) ./$<
verify-ms:  v_ms  ; $(RUN) ./$<
verify-mm:  v_mm  ; $(RUN) ./$<
verify-cmp: v_cmp ; $(RUN) ./$<
verify-chr: v_chr ; $(RUN) ./$<

# --- quick prod-vs-libc timers ---------------------------------------------
# memmove/memcmp/memchr have no perf-counter harness; these are the substitute.
# Real timing needs real hardware, so these are not run under $(RUN).

t_mm:  bench_mm.c k_mm.o
	$(CC) $(CFLAGS) $^ -o $@
t_cmp: bench_cmp.c k_cmp.o
	$(CC) $(CFLAGS) $^ -o $@
t_chr: bench_chr.c k_chr.o
	$(CC) $(CFLAGS) $^ -o $@

SIZE  ?= 65536
ITERS ?= 4000

bench: $(TIMERS)
	@for t in $(TIMERS); do echo "=== $$t ($(SIZE) bytes) ==="; \
		$(PIN) ./$$t $(SIZE) $(ITERS) || exit 1; done

# --- sweeps -----------------------------------------------------------------
# These shell out; the scripts do their own building and pinning.

FN ?= memcpy

search:
	sh search.sh $(FN)

strlen:
	sh strlen_run.sh

clean:
	rm -f $(VERIFIERS) $(TIMERS) k_*.o h_*.o mc_*.o ms_*.o slb_* slb_*.err
	rm -rf build_memcpy build_memmove build_memset build_memcmp build_memchr
	rm -f search_memcpy search_memmove search_memset search_memcmp search_memchr
	find . -maxdepth 1 -name 'bench_*' ! -name '*.c' -exec rm -f {} +
