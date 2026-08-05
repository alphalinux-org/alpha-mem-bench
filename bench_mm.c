/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Quick prod-vs-libc memmove timing (cold, non-overlapping forward copy).
 * argv: size iters.  Prints cyc/call for memmove_test and libc memmove. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

extern void *memmove_test(void *, const void *, size_t);
#define BUF (128UL*1024*1024)
static inline uint32_t rpcc(void){ return (uint32_t)__builtin_alpha_rpcc(); }

static double run(void *(*f)(void*,const void*,size_t),
		  char *d, char *s, size_t size, unsigned long it)
{
	uint32_t best = 0xffffffffu; volatile long sink = 0;
	for (int r = 0; r < 3; r++) {
		size_t step = (size + 127) & ~(size_t)63, span = BUF - size - 64, off = 0;
		uint32_t t0 = rpcc();
		for (unsigned long i = 0; i < it; i++) {
			sink += (long)f(d + off, s + off, size);
			off += step; if (off >= span) off = (off - span) & 63;
		}
		uint32_t dd = rpcc() - t0; if (dd < best) best = dd;
		(void)sink;
	}
	return (double)best / it;
}

int main(int argc, char **argv)
{
	size_t size = argc > 1 ? strtoul(argv[1], 0, 0) : 65536;
	unsigned long it = argc > 2 ? strtoul(argv[2], 0, 0) : 4000;
	char *s, *d;
	if (posix_memalign((void**)&s, 8192, BUF) || posix_memalign((void**)&d, 8192, BUF)) return 1;
	memset(s, 0x5a, BUF); memset(d, 0, BUF);
	printf("size=%zu  prod=%.1f  libc=%.1f  cyc/call  (%.2fx)\n",
	       size, run(memmove_test, d, s, size, it), run(memmove, d, s, size, it),
	       run(memmove, d, s, size, it) / run(memmove_test, d, s, size, it));
	return 0;
}
