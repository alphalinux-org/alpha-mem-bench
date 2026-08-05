/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Self-timing parameter-sweep driver for the mem* search kernels.
 *
 *   KIND 0 = memcpy   (fn(dst, src, n))
 *   KIND 1 = memset   (fn(dst, c,   n))
 *
 * Built once against a generated config list (configs.inc, CFG(fn,src,dst,dist)).
 * Modes:
 *   verify              correctness-check every config vs libc, print PASS/FAIL
 *   hot   SZ AL [it]    time every config, buffers resident
 *   cold  SZ AL [it]    time every config, buffers walked >> cache
 * Emits CSV: fn,src_pf,dst_pf,dist,mode,size,align,cyc_per_call
 * Cycles via rpcc (32-bit), min over reps, pinned externally with taskset.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#ifndef KIND
#define KIND 0
#endif

#if KIND == 0
typedef void *(*memfn)(void *, const void *, size_t);
#define CALL(f,dst,src,val,n) (f)((dst),(src),(n))
#define NAME "memcpy"
#else
typedef void *(*memfn)(void *, int, size_t);
#define CALL(f,dst,src,val,n) (f)((dst),(int)(val),(n))
#define NAME "memset"
#endif

struct cfg { const char *name; memfn fn; int src_pf, dst_pf, dist, shape; };

#ifndef CONFIGS_FILE
#define CONFIGS_FILE "configs.inc"
#endif
#define CFG(fn,s,d,dist,shape) extern void *fn();
#include CONFIGS_FILE
#undef CFG
#define CFG(fn,s,d,dist,shape) { #fn, (memfn)fn, s, d, dist, shape },
static struct cfg cfgs[] = {
#include CONFIGS_FILE
};
#undef CFG
#define NCFG ((int)(sizeof cfgs / sizeof cfgs[0]))

static const char *pfname(int p) {
	static const char *n[] = { "none","read","mod","modEN","wh64","wh64en" };
	return (p >= 0 && p <= 5) ? n[p] : "?";
}

static inline uint32_t rpcc(void) {
	return (uint32_t)__builtin_alpha_rpcc();
}

#define HOT_BUF  (8UL  * 1024 * 1024)
#define COLD_BUF (128UL * 1024 * 1024)

static char *sbuf, *dbuf;

/* one timed run of cfg c; returns min cyc/call over reps */
static double bench(struct cfg *c, int cold, size_t size, size_t align,
		    unsigned long iters, int reps)
{
	uint32_t best = 0xffffffffu;
	for (int r = 0; r < reps; r++) {
		uint32_t t0, t1;
		if (!cold) {
			char *src = sbuf + align, *dst = dbuf + align;
			t0 = rpcc();
			for (unsigned long i = 0; i < iters; i++) {
				CALL(c->fn, dst, src, i, size);
				__asm__ __volatile__("" : : "r"(dst) : "memory");
			}
			t1 = rpcc();
		} else {
			size_t step = (size + align + 127) & ~(size_t)63;
			if (!step) step = 64;
			size_t span = COLD_BUF - size - align - 64;
			size_t off = 0;
			t0 = rpcc();
			for (unsigned long i = 0; i < iters; i++) {
				char *src = sbuf + off + align;
				char *dst = dbuf + off + align;
				CALL(c->fn, dst, src, i, size);
				__asm__ __volatile__("" : : "r"(dst) : "memory");
				off += step;
				if (off >= span) off = (off - span) & 63;
			}
			t1 = rpcc();
		}
		uint32_t d = t1 - t0;		/* 32-bit wrap is automatic */
		if (d < best) best = d;
	}
	return (double)best / (double)iters;
}

/* libc reference, wrapped to the same prototype */
#if KIND == 0
static void *ref(void *d, const void *s, size_t n) { return memcpy(d, s, n); }
#else
static void *ref(void *d, int s, size_t n) { return memset(d, s, n); }
#endif

static int verify_one(struct cfg *c)
{
	enum { PAD = 64, MAX = 4200 };
	static unsigned char src[MAX + 2*PAD], a[MAX + 2*PAD], b[MAX + 2*PAD];
	for (size_t i = 0; i < sizeof src; i++) src[i] = (unsigned char)(i*7+3);
	for (size_t size = 0; size <= 4100; size += (size > 200 ? 17 : 1)) {
		for (int sa = 0; sa < 8; sa++) {
			for (int da = 0; da < 8; da++) {
				memset(a, 0x5a, sizeof a);
				memset(b, 0x5a, sizeof b);
				unsigned char *pa = a + PAD + da, *pb = b + PAD + da;
				unsigned char *ps = src + PAD + sa;
				void *r;
#if KIND == 0
				r = c->fn(pa, ps, size); ref(pb, ps, size);
#else
				int val = (int)(size*131 + sa);
				r = c->fn(pa, val, size); ref(pb, val, size);
#endif
				if (r != pa || memcmp(a, b, sizeof a))
					return 0;
			}
		}
	}
	return 1;
}

int main(int argc, char **argv)
{
	const char *mode = argc > 1 ? argv[1] : "verify";

	if (!strcmp(mode, "verify")) {
		int bad = 0;
		for (int i = 0; i < NCFG; i++) {
			int ok = verify_one(&cfgs[i]);
			printf("%-22s %s\n", cfgs[i].name, ok ? "PASS" : "FAIL");
			if (!ok) bad++;
		}
		printf("# %d/%d passed\n", NCFG - bad, NCFG);
		return bad != 0;
	}

	int cold = !strcmp(mode, "cold");
	size_t size  = argc > 2 ? strtoul(argv[2], NULL, 0) : 4096;
	size_t align = argc > 3 ? strtoul(argv[3], NULL, 0) : 0;
	unsigned long iters = argc > 4 ? strtoul(argv[4], NULL, 0) : 0;
	int reps = argc > 5 ? atoi(argv[5]) : 3;
	if (!iters) {				/* auto-scale: ~4e8 cycles total */
		iters = 400000000UL / (size + 100);
		if (iters < 50) iters = 50;
		if (iters > 4000000) iters = 4000000;
	}

	size_t bufsz = cold ? COLD_BUF : HOT_BUF;
	if (posix_memalign((void **)&sbuf, 8192, bufsz)) return 1;
	if (posix_memalign((void **)&dbuf, 8192, bufsz)) return 1;
	memset(sbuf, 0x5a, bufsz);
	memset(dbuf, 0, bufsz);

	struct cfg libc = { "libc", (memfn)ref, -1, -1, 0, 0 };
	for (int i = -1; i < NCFG; i++) {
		struct cfg *c = (i < 0) ? &libc : &cfgs[i];
		double cpc = bench(c, cold, size, align, iters, reps);
		printf("%s,%s,%s,%d,%d,%s,%zu,%zu,%.1f\n",
		       c->name, pfname(c->src_pf), pfname(c->dst_pf),
		       c->dist, c->shape, mode, size, align, cpc);
		fflush(stdout);
	}
	return 0;
}
