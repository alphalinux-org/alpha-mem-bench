/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Quick memchr timing (cold, absent byte -> full scan). argv: size iters.
 * Links one memchr_test; prints its cyc/call (compare across builds). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

extern void *memchr_test(const void *, int, size_t);
#define BUF (128UL*1024*1024)
static inline uint32_t rpcc(void){ return (uint32_t)__builtin_alpha_rpcc(); }

int main(int argc, char **argv)
{
	size_t size = argc > 1 ? strtoul(argv[1], 0, 0) : 65536;
	unsigned long it = argc > 2 ? strtoul(argv[2], 0, 0) : 4000;
	char *a;
	if (posix_memalign((void**)&a, 8192, BUF)) return 1;
	memset(a, 0x5a, BUF);			/* no 0x00 -> searching 0 scans fully */
	uint32_t best = 0xffffffffu; volatile long sink = 0;
	for (int r = 0; r < 3; r++) {
		size_t step = (size + 127) & ~(size_t)63, span = BUF - size - 64, off = 0;
		uint32_t t0 = rpcc();
		for (unsigned long i = 0; i < it; i++) {
			sink += (long)memchr_test(a + off, 0, size);
			off += step; if (off >= span) off = (off - span) & 63;
		}
		uint32_t d = rpcc() - t0; if (d < best) best = d;
		(void)sink;
	}
	printf("size=%-7zu  %.1f cyc/call\n", size, (double)best / it);
	return 0;
}
