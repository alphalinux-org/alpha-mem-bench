/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Correctness for a memchr exported as memchr_test, vs libc memchr:
 * sweeps length and alignment, searching for a present byte at several
 * positions and an absent byte. */
#include <stdio.h>
#include <string.h>

extern void *memchr_test(const void *, int, size_t);

int main(void)
{
	enum { PAD = 64, MAX = 4200 };
	static unsigned char A[MAX + 2*PAD];
	int fails = 0;
	for (size_t i = 0; i < sizeof A; i++) A[i] = (unsigned char)(i*7 + 3);

	for (size_t n = 0; n <= 4100; n += (n > 256 ? 11 : 1)) {
		for (int a = 0; a < 8; a++) {
			unsigned char *p = A + PAD + a;
			/* absent byte */
			int c = 0xAA;
			for (size_t j = 0; j < n; j++) if (p[j] == 0xAA) p[j] ^= 1;
			if (memchr_test(p, c, n) != memchr(p, c, n)) {
				printf("FAIL absent n=%zu a=%d\n", n, a); if (++fails > 20) return 1;
			}
			/* present byte at several positions */
			if (n)
				for (size_t k = 0; k < n; k += (n > 64 ? n/8 + 1 : 1)) {
					int cc = p[k];
					if (memchr_test(p, cc, n) != memchr(p, cc, n)) {
						printf("FAIL present n=%zu a=%d k=%zu\n", n, a, k);
						if (++fails > 20) return 1;
					}
				}
		}
	}
	printf(fails ? "FAILS %d\n" : "OK all passed\n", fails);
	return fails != 0;
}
