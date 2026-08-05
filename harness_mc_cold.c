/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* memcpy cold microbenchmark: src and dst buffers each >> L2, moving offset
 * so each copy hits memory long-evicted from cache. Exercises prefetch.
 *   sudo perf stat -e r4,r1 ./bench_cold <size> <align> <iters>
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

extern void *memcpy_test(void *, const void *, size_t);

#define BUFSZ (256UL * 1024 * 1024)   /* 256 MB, >> 1.8MB L2 */

int
main(int argc, char **argv)
{
	size_t size  = argc > 1 ? strtoul(argv[1], NULL, 0) : 64;
	size_t align = argc > 2 ? strtoul(argv[2], NULL, 0) : 0;
	unsigned long iters = argc > 3 ? strtoul(argv[3], NULL, 0) : 1000000;

	char *sbuf, *dbuf;
	if (posix_memalign((void **)&sbuf, 8192, BUFSZ)) return 1;
	if (posix_memalign((void **)&dbuf, 8192, BUFSZ)) return 1;
	memset(sbuf, 0x5a, BUFSZ);
	memset(dbuf, 0, BUFSZ);

	size_t step = (size + align + 127) & ~(size_t)63;
	if (step == 0) step = 64;
	size_t span = BUFSZ - size - align - 64;
	size_t off = 0;

	unsigned long i;
	for (i = 0; i < iters; i++) {
		char *src = sbuf + off + align;
		char *dst = dbuf + off + align;
		memcpy_test(dst, src, size);
		__asm__ __volatile__("" : : "r"(dst), "r"(src) : "memory");
		off += step;
		if (off >= span) off = (off - span) & 63;
	}
	return 0;
}
