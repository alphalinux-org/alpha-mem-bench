/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Correctness for mempcpy exported as mempcpy_test: same bytes as memcpy and
 * return value == dst + n, across sizes and independent src/dst alignment. */
#include <stdio.h>
#include <string.h>

extern void *mempcpy_test(void *, const void *, size_t);

int main(void)
{
	enum { PAD = 64, MAX = 4200 };
	static unsigned char S[MAX + 2*PAD], A[MAX + 2*PAD], B[MAX + 2*PAD];
	for (size_t i = 0; i < sizeof S; i++) S[i] = (unsigned char)(i*7 + 3);
	int fails = 0;
	for (size_t n = 0; n <= 4100; n += (n > 256 ? 11 : 1)) {
		for (int sa = 0; sa < 8; sa++) {
			for (int da = 0; da < 8; da++) {
				memset(A, 0x5a, sizeof A); memset(B, 0x5a, sizeof B);
				unsigned char *pa = A + PAD + da, *pb = B + PAD + da;
				const unsigned char *ps = S + PAD + sa;
				void *r = mempcpy_test(pa, ps, n);
				memcpy(pb, ps, n);
				if (r != pa + n || memcmp(A, B, sizeof A)) {
					printf("FAIL n=%zu sa=%d da=%d ret%s\n", n, sa, da,
					       r != pa + n ? " BAD" : "");
					if (++fails > 20) return 1;
				}
			}
		}
	}
	printf(fails ? "FAILS %d\n" : "OK all passed\n", fails);
	return fails != 0;
}
