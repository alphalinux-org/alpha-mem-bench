/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* memcpy hot microbenchmark. Calls memcpy_test(dst, src, n) in a loop.
 *   sudo perf stat -e r4,r1 ./bench <size> <align> <iters>
 *   r4 = EV67_MBOXREPLAY, r1 = EV67_CYCLES
 * align applies to BOTH src and dst (same mod8 -> aligned fast path).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

extern void *memcpy_test(void *, const void *, size_t);

#define BUFSZ (8 * 1024 * 1024)

int
main(int argc, char **argv)
{
	size_t size  = argc > 1 ? strtoul(argv[1], NULL, 0) : 64;
	size_t align = argc > 2 ? strtoul(argv[2], NULL, 0) : 0;
	unsigned long iters = argc > 3 ? strtoul(argv[3], NULL, 0) : 1000000;

	char *sbuf, *dbuf;
	if (posix_memalign((void **)&sbuf, 8192, BUFSZ)) return 1;
	if (posix_memalign((void **)&dbuf, 8192, BUFSZ)) return 1;
	char *src = sbuf + align;
	char *dst = dbuf + align;
	if (size + align > BUFSZ) { fprintf(stderr, "too big\n"); return 1; }

	memset(sbuf, 0x5a, BUFSZ);
	memset(dbuf, 0, BUFSZ);

	unsigned long i;
	for (i = 0; i < iters; i++) {
		memcpy_test(dst, src, size);
		__asm__ __volatile__("" : : "r"(dst), "r"(src) : "memory");
	}
	volatile char sink = dst[size ? size - 1 : 0];
	(void)sink;
	return 0;
}
