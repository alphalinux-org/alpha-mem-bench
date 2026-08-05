/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Cold-memory variant: large buffer (>> L2), moving offset so each memset
 * hits memory evicted from cache. Exercises wh64's read-for-ownership avoidance.
 *   sudo perf stat -e r4,r1 ./bench_cold <size> <align> <iters>
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

extern void *memset_test(void *, int, size_t);

#define BUFSZ (256UL * 1024 * 1024)   /* 256 MB, >> 1.8MB L2 */

int
main(int argc, char **argv)
{
	size_t size  = argc > 1 ? strtoul(argv[1], NULL, 0) : 64;
	size_t align = argc > 2 ? strtoul(argv[2], NULL, 0) : 0;
	unsigned long iters = argc > 3 ? strtoul(argv[3], NULL, 0) : 1000000;

	char *buf;
	if (posix_memalign((void **)&buf, 8192, BUFSZ))
		return 1;
	memset(buf, 1, BUFSZ);   /* fault in all pages once */

	/* stride keeps successive writes far apart and walks the whole buffer
	 * so a region is long-evicted before it is written again. */
	size_t step = (size + align + 127) & ~(size_t)63;
	if (step == 0) step = 64;
	size_t span = BUFSZ - size - align - 64;
	size_t off = 0;

	unsigned long i;
	for (i = 0; i < iters; i++) {
		char *dst = buf + off + align;
		memset_test(dst, (int)i, size);
		__asm__ __volatile__("" : : "r"(dst) : "memory");
		off += step;
		if (off >= span) off = (off - span) & 63;  /* wrap, vary phase */
	}
	return 0;
}
