/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Correctness for a memcmp implementation exported as memcmp_test, vs libc
 * memcmp: sweeps length, both alignments, and a differing byte at many
 * positions (and the all-equal case). Compares the SIGN of the result. */
#include <stdio.h>
#include <string.h>

extern int memcmp_test(const void *, const void *, size_t);

static int sgn(int x) { return (x > 0) - (x < 0); }

int main(void)
{
	enum { PAD = 64, MAX = 4200 };
	static unsigned char A[MAX + 2*PAD], B[MAX + 2*PAD], S[MAX + 2*PAD];
	for (size_t i = 0; i < sizeof S; i++) S[i] = (unsigned char)(i*7 + 3);
	int fails = 0;

	for (size_t n = 0; n <= 4100; n += (n > 256 ? 11 : 1)) {
		for (int aa = 0; aa < 8; aa++) {
			for (int ba = 0; ba < 8; ba++) {
				unsigned char *pa = A + PAD + aa, *pb = B + PAD + ba;
				memcpy(pa, S + PAD, n);
				memcpy(pb, S + PAD, n);
				/* equal case */
				if (sgn(memcmp_test(pa, pb, n)) != sgn(memcmp(pa, pb, n))) {
					printf("FAIL eq n=%zu aa=%d ba=%d\n", n, aa, ba);
					if (++fails > 20) return 1;
				}
				/* one differing byte at several positions */
				for (size_t k = 0; k < n; k += (n > 64 ? n/8 + 1 : 1)) {
					unsigned char sv = pb[k];
					pb[k] ^= 0x80;
					if (sgn(memcmp_test(pa, pb, n)) != sgn(memcmp(pa, pb, n))) {
						printf("FAIL diff n=%zu aa=%d ba=%d k=%zu\n", n, aa, ba, k);
						if (++fails > 20) return 1;
					}
					pb[k] = sv;
				}
			}
		}
	}
	printf(fails ? "FAILS %d\n" : "OK all passed\n", fails);
	return fails != 0;
}
