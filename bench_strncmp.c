/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* rpcc-timed strncmp harness: strncmp_impl vs the system libc strncmp.
 * Hot (in-cache).  Run pinned to one CPU.
 *
 *   cc -O2 -mcpu=ev67 strncmp_std.S bench_strncmp.c -o bsn
 *   taskset -c "$(($(getconf _NPROCESSORS_ONLN) - 1))" ./bsn [reps]
 *
 * Sweeps length x alignment pair x which limit ends the comparison.  Prints
 * cyc/call for both and the ratio; above 1.00 means the assembly is faster.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

extern long strncmp_impl(const char *, const char *, unsigned long);

typedef long (*cmpfn)(const char *, const char *, unsigned long);

static long libc_strncmp(const char *a, const char *b, unsigned long n)
{
	return strncmp(a, b, n);
}

static inline uint32_t rpcc(void) { return (uint32_t)__builtin_alpha_rpcc(); }

#define ARENA (1 << 20)
static char ba[ARENA + 64] __attribute__((aligned(64)));
static char bb[ARENA + 64] __attribute__((aligned(64)));

static volatile long sink;

static double timeit(cmpfn f, const char *a, const char *b, unsigned long n,
		     int reps)
{
	uint32_t best = 0xffffffffu;
	for (int i = 0; i < 64; i++)
		sink += f(a, b, n);
	for (int r = 0; r < reps; r++) {
		uint32_t t0 = rpcc();
		sink += f(a, b, n);
		sink += f(a, b, n);
		sink += f(a, b, n);
		sink += f(a, b, n);
		uint32_t d = rpcc() - t0;
		if (d < best)
			best = d;
	}
	return best / 4.0;
}

static const int lens[] = { 1, 3, 7, 8, 15, 16, 31, 32, 63, 64,
			    127, 255, 511, 1023, 4095 };
#define NL (int)(sizeof lens / sizeof lens[0])

/* s1 alignment, s2 alignment.  The co-aligned pair takes the aligned word
   loop; the others take the shift-merged path, which is the one worth
   watching.  */
static const int aligns[][2] = { { 0, 0 }, { 0, 1 }, { 3, 3 }, { 1, 4 } };
#define NA (int)(sizeof aligns / sizeof aligns[0])

int main(int argc, char **argv)
{
	int reps = argc > 1 ? atoi(argv[1]) : 2000;

	/* Correctness first: a wrong routine is not worth timing. */
	for (int ai = 0; ai < NA; ai++) {
		for (int li = 0; li < NL; li++) {
			int len = lens[li];
			char *a = ba + aligns[ai][0], *b = bb + aligns[ai][1];
			memset(a, 'x', len); a[len] = 0;
			memset(b, 'x', len); b[len] = 0;
			for (unsigned long n = 0; n <= (unsigned long)len + 1; n++) {
				long got = strncmp_impl(a, b, n);
				long want = strncmp(a, b, n);
				if ((got > 0) - (got < 0) != (want > 0) - (want < 0)) {
					printf("FAIL a=%d b=%d len=%d n=%lu got=%ld want=%ld\n",
					       aligns[ai][0], aligns[ai][1], len, n, got, want);
					return 1;
				}
			}
			b[len - (len > 0)] = 'y';	/* differ in the last byte */
			long got = strncmp_impl(a, b, len);
			long want = strncmp(a, b, len);
			if ((got > 0) - (got < 0) != (want > 0) - (want < 0)) {
				printf("FAIL(diff) a=%d b=%d len=%d got=%ld want=%ld\n",
				       aligns[ai][0], aligns[ai][1], len, got, want);
				return 1;
			}
		}
	}

	printf("# a1 a2 len stop  impl_c/c   libc_c/c  ratio\n");
	for (int ai = 0; ai < NA; ai++) {
		for (int li = 0; li < NL; li++) {
			int len = lens[li];
			char *a = ba + aligns[ai][0], *b = bb + aligns[ai][1];
			memset(a, 'x', len); a[len] = 0;
			memset(b, 'x', len); b[len] = 0;

			/* stop=null: n runs past the terminator, so the null
			   ends it.  stop=limit: n ends it before the null. */
			unsigned long ns[2] = { (unsigned long)len + 1,
						(unsigned long)len / 2 };
			const char *tag[2] = { "null", "limit" };
			for (int k = 0; k < 2; k++) {
				if (ns[k] == 0)
					continue;
				double p = timeit(strncmp_impl, a, b, ns[k], reps);
				double l = timeit(libc_strncmp, a, b, ns[k], reps);
				printf("%3d %2d %5d %-5s %9.1f %10.1f %6.2f\n",
				       aligns[ai][0], aligns[ai][1], len, tag[k],
				       p, l, p > 0 ? l / p : 0.0);
			}
		}
	}
	return 0;
}
