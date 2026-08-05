/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Quick prod-vs-libc memcmp timing (cold, equal buffers -> full scan).
 * argv: size iters.  Prints cyc/call for memcmp_test and libc memcmp. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

extern int memcmp_test(const void *, const void *, size_t);
#define BUF (128UL*1024*1024)
static inline uint32_t rpcc(void){ return (uint32_t)__builtin_alpha_rpcc(); }

static double run(int (*f)(const void*,const void*,size_t),
		  char *a, char *b, size_t size, unsigned long it)
{
	uint32_t best = 0xffffffffu; volatile long sink = 0;
	for (int r = 0; r < 3; r++) {
		size_t step = (size + 127) & ~(size_t)63, span = BUF - size - 64, off = 0;
		uint32_t t0 = rpcc();
		for (unsigned long i = 0; i < it; i++) {
			sink += f(a + off, b + off, size);
			off += step; if (off >= span) off = (off - span) & 63;
		}
		uint32_t d = rpcc() - t0; if (d < best) best = d;
		(void)sink;
	}
	return (double)best / it;
}

int main(int argc, char **argv)
{
	size_t size = argc > 1 ? strtoul(argv[1], 0, 0) : 65536;
	unsigned long it = argc > 2 ? strtoul(argv[2], 0, 0) : 4000;
	char *a, *b;
	if (posix_memalign((void**)&a, 8192, BUF) || posix_memalign((void**)&b, 8192, BUF)) return 1;
	memset(a, 0x5a, BUF); memset(b, 0x5a, BUF);
	printf("size=%zu  prod=%.1f  libc=%.1f  cyc/call  (%.2fx)\n",
	       size, run(memcmp_test, a, b, size, it), run(memcmp, a, b, size, it),
	       run(memcmp, a, b, size, it) / run(memcmp_test, a, b, size, it));
	return 0;
}
