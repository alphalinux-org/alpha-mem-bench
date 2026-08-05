/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Correctness: compare memcpy_test against libc memcpy over many
 * size / src-align / dst-align combos, with guard bytes. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern void *memcpy_test(void *, const void *, size_t);

#define PAD 64
#define MAX 4200

int main(void)
{
	static unsigned char src[MAX + 2*PAD];
	static unsigned char a[MAX + 2*PAD], b[MAX + 2*PAD];
	int fails = 0;
	for (size_t i = 0; i < sizeof src; i++) src[i] = (unsigned char)(i*7+3);

	for (size_t size = 0; size <= 4100; size++) {
		for (int sa = 0; sa < 16; sa++) {
			for (int da = 0; da < 16; da++) {
				memset(a, 0x5a, sizeof a);
				memset(b, 0x5a, sizeof b);
				unsigned char *pa = a + PAD + da;
				unsigned char *pb = b + PAD + da;
				const unsigned char *ps = src + PAD + sa;
				void *r = memcpy_test(pa, ps, size);
				memcpy(pb, ps, size);
				if (r != pa) { printf("FAIL retval size=%zu sa=%d da=%d\n", size, sa, da); fails++; }
				if (memcmp(a, b, sizeof a)) {
					printf("FAIL data size=%zu sa=%d da=%d\n", size, sa, da);
					if (++fails > 20) return 1;
				}
			}
		}
		if (size > 200) size += 13;
	}
	printf(fails ? "FAILURES: %d\n" : "OK all passed\n", fails);
	return fails != 0;
}
