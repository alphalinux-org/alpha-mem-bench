/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* memset microbenchmark harness for alpha ev6/ev7.
 * Calls memset_test(dst, c, n) in a loop. Size/align/iters from argv.
 * Intended to be wrapped by: sudo perf stat -e r4,r1 ./bench <size> <align> <iters>
 *   r4 = EV67_MBOXREPLAY, r1 = EV67_CYCLES
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

extern void *memset_test(void *, int, size_t);

#define BUFSZ (8 * 1024 * 1024)

int
main(int argc, char **argv)
{
	size_t size  = argc > 1 ? strtoul(argv[1], NULL, 0) : 64;
	size_t align = argc > 2 ? strtoul(argv[2], NULL, 0) : 0;
	unsigned long iters = argc > 3 ? strtoul(argv[3], NULL, 0) : 1000000;

	/* page-aligned buffer, then apply requested misalignment */
	char *buf;
	if (posix_memalign((void **)&buf, 8192, BUFSZ))
		return 1;
	char *dst = buf + align;
	if (size + align > BUFSZ) {
		fprintf(stderr, "size+align too big\n");
		return 1;
	}

	/* touch it so pages are resident and lines may be present */
	memset(buf, 0, BUFSZ);

	unsigned long i;
	for (i = 0; i < iters; i++) {
		memset_test(dst, (int)i, size);
		/* prevent the loop being optimized away */
		__asm__ __volatile__("" : : "r"(dst) : "memory");
	}

	/* consume a byte so the writes are observable */
	volatile char sink = dst[size ? size - 1 : 0];
	(void)sink;
	return 0;
}
