/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Self-timing parameter-sweep driver for the mem* search kernels.
 *
 *   KIND 0 = memcpy / memmove   fn(dst, src, n) -> dst
 *   KIND 1 = memset             fn(dst, c,   n) -> dst
 *   KIND 2 = memcmp             fn(a,   b,   n) -> sign
 *   KIND 3 = memchr             fn(s,   c,   n) -> ptr|NULL
 *
 * Built once against a generated config list (configs.inc, CFG(fn,src,dst,dist,shape)).
 * Modes: verify | hot SZ AL [it] | cold SZ AL [it].
 * Emits CSV: fn,src_pf,dst_pf,dist,shape,mode,size,align,cyc_per_call.
 * Cycles via rpcc (32-bit), min over reps, pinned externally with taskset.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#ifndef KIND
#define KIND 0
#endif

typedef void *(*cpyfn)(void *, const void *, size_t);
typedef void *(*setfn)(void *, int, size_t);
typedef int   (*cmpfn)(const void *, const void *, size_t);
typedef void *(*chrfn)(const void *, int, size_t);

#if   KIND == 0
#define NAME "memcpy"
#define CALLV(f,d,s,v,n) ((unsigned long)(uintptr_t)((cpyfn)(f))((d),(s),(n)))
#elif KIND == 1
#define NAME "memset"
#define CALLV(f,d,s,v,n) ((unsigned long)(uintptr_t)((setfn)(f))((d),(int)(v),(n)))
#elif KIND == 2
#define NAME "memcmp"
#define CALLV(f,d,s,v,n) ((unsigned long)(long)((cmpfn)(f))((d),(s),(n)))
#elif KIND == 3
#define NAME "memchr"
#define CALLV(f,d,s,v,n) ((unsigned long)(uintptr_t)((chrfn)(f))((s),0,(n)))
#endif

struct cfg { const char *name; void *fn; int src_pf, dst_pf, dist, shape; };

#ifndef CONFIGS_FILE
#define CONFIGS_FILE "configs.inc"
#endif
#define CFG(fn,s,d,dist,shape) extern void *fn();
#include CONFIGS_FILE
#undef CFG
#define CFG(fn,s,d,dist,shape) { #fn, (void *)fn, s, d, dist, shape },
static struct cfg cfgs[] = {
#include CONFIGS_FILE
};
#undef CFG
#define NCFG ((int)(sizeof cfgs / sizeof cfgs[0]))

static const char *pfname(int p) {
	static const char *n[] = { "none","read","mod","modEN","wh64","wh64en" };
	return (p >= 0 && p <= 5) ? n[p] : "?";
}

static inline uint32_t rpcc(void) { return (uint32_t)__builtin_alpha_rpcc(); }

#define HOT_BUF  (8UL   * 1024 * 1024)
#define COLD_BUF (128UL * 1024 * 1024)

static char *sbuf, *dbuf;
volatile unsigned long g_sink;

/* min cyc/call over reps */
static double bench(struct cfg *c, int cold, size_t size, size_t align,
		    unsigned long iters, int reps)
{
	uint32_t best = 0xffffffffu;
	unsigned long sink = 0;
	for (int r = 0; r < reps; r++) {
		uint32_t t0, t1;
		if (!cold) {
			char *src = sbuf + align, *dst = dbuf + align;
			t0 = rpcc();
			for (unsigned long i = 0; i < iters; i++)
				sink += CALLV(c->fn, dst, src, i, size);
			t1 = rpcc();
		} else {
			size_t step = (size + align + 127) & ~(size_t)63;
			if (!step) step = 64;
			size_t span = COLD_BUF - size - align - 64;
			size_t off = 0;
			t0 = rpcc();
			for (unsigned long i = 0; i < iters; i++) {
				char *src = sbuf + off + align, *dst = dbuf + off + align;
				sink += CALLV(c->fn, dst, src, i, size);
				off += step;
				if (off >= span) off = (off - span) & 63;
			}
			t1 = rpcc();
		}
		uint32_t d = t1 - t0;
		if (d < best) best = d;
	}
	g_sink += sink;
	return (double)best / (double)iters;
}

/* ---- correctness vs libc ---- */
static int verify_one(struct cfg *c)
{
	enum { PAD = 64, MAX = 4200 };
	static unsigned char A[MAX + 2*PAD], B[MAX + 2*PAD], S[MAX + 2*PAD];
	for (size_t i = 0; i < sizeof S; i++) S[i] = (unsigned char)(i*7 + 3);

	for (size_t size = 0; size <= 4100; size += (size > 200 ? 17 : 1)) {
	    for (int sa = 0; sa < 8; sa++) {
		for (int da = 0; da < 8; da++) {
			unsigned char *pa = A + PAD + da, *pb = B + PAD + da;
			unsigned char *ps = S + PAD + sa;
#if KIND == 0    /* memcpy / memmove (forward, non-overlapping) */
			memset(A, 0x5a, sizeof A); memset(B, 0x5a, sizeof B);
			void *r = ((cpyfn)c->fn)(pa, ps, size);
			memcpy(pb, ps, size);
			if (r != pa || memcmp(A, B, sizeof A)) return 0;
#elif KIND == 1  /* memset */
			memset(A, 0x5a, sizeof A); memset(B, 0x5a, sizeof B);
			int v = (int)(size*131 + sa);
			void *r = ((setfn)c->fn)(pa, v, size);
			memset(pb, v, size);
			if (r != pa || memcmp(A, B, sizeof A)) return 0;
#elif KIND == 2  /* memcmp: equal, and one differing byte at a few positions */
			memcpy(pa, ps, size); memcpy(pb, ps, size);
			int g = ((cmpfn)c->fn)(pa, pb, size), e = memcmp(pa, pb, size);
			if ((g > 0) - (g < 0) != (e > 0) - (e < 0)) return 0;
			if (size) {
				size_t pos[3] = { 0, size/2, size-1 };
				for (int k = 0; k < 3; k++) {
					unsigned char save = pb[pos[k]];
					pb[pos[k]] ^= 0x80;
					g = ((cmpfn)c->fn)(pa, pb, size);
					e = memcmp(pa, pb, size);
					if ((g>0)-(g<0) != (e>0)-(e<0)) return 0;
					pb[pos[k]] = save;
				}
			}
#elif KIND == 3  /* memchr: target present at various spots, and absent */
			memcpy(pa, ps, size);
			int tests = size ? 4 : 1;
			for (int k = 0; k < tests; k++) {
				int c2; size_t pos = 0;
				if (k == 3 || !size) { c2 = 0xAA;          /* force absent */
					for (size_t j=0;j<size;j++) if(pa[j]==0xAA) pa[j]^=1; }
				else { pos = (k==0)?0:(k==1)?size/2:size-1; c2 = pa[pos]; }
				void *g = ((chrfn)c->fn)(pa, c2, size);
				void *e = memchr(pa, c2, size);
				if (g != e) return 0;
			}
#endif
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
	if (!iters) {
		iters = 400000000UL / (size + 100);
		if (iters < 50) iters = 50;
		if (iters > 4000000) iters = 4000000;
	}

	size_t bufsz = cold ? COLD_BUF : HOT_BUF;
	if (posix_memalign((void **)&sbuf, 8192, bufsz)) return 1;
	if (posix_memalign((void **)&dbuf, 8192, bufsz)) return 1;
	memset(sbuf, 0x5a, bufsz);
#if KIND == 2
	memset(dbuf, 0x5a, bufsz);	/* equal buffers -> full-length compare */
#else
	memset(dbuf, 0, bufsz);		/* memchr (KIND 3) scans sbuf for absent 0 */
#endif

	/* libc reference as a baseline row */
#if   KIND == 0
	void *reffn = (void *)memcpy;
#elif KIND == 1
	void *reffn = (void *)memset;
#elif KIND == 2
	void *reffn = (void *)memcmp;
#else
	void *reffn = (void *)memchr;
#endif
	struct cfg libc = { "libc", reffn, -1, -1, 0, 0 };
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
