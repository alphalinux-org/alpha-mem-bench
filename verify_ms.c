/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Correctness: compare memset_test against libc memset over many
 * size/align/value combos, with guard bytes to catch over/underrun. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern void *memset_test(void *, int, size_t);

#define PAD 32
#define MAX 4200

int main(void)
{
	static unsigned char a[MAX + 2*PAD], b[MAX + 2*PAD];
	int fails = 0;
	for (size_t size = 0; size <= 4100; size++) {
		for (int align = 0; align < 16; align++) {
			for (int vi = 0; vi < 3; vi++) {
				int val = (int[]){0, 0xa5, 0xff}[vi];
				memset(a, 0x5a, sizeof a);
				memset(b, 0x5a, sizeof b);
				unsigned char *pa = a + PAD + align;
				unsigned char *pb = b + PAD + align;
				void *r = memset_test(pa, val, size);
				memset(pb, val, size);
				if (r != pa) { printf("FAIL retval size=%zu align=%d\n", size, align); fails++; }
				if (memcmp(a, b, sizeof a)) {
					printf("FAIL data size=%zu align=%d val=0x%x\n", size, align, val);
					fails++;
					if (fails > 20) return 1;
				}
			}
		}
		if (size > 200) size += 7; /* thin out large sizes */
	}
	printf(fails ? "FAILURES: %d\n" : "OK all passed\n", fails);
	return fails != 0;
}
