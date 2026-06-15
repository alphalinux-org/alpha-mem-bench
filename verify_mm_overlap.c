/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* memmove overlap/backward correctness vs libc memmove.
 * Build: cc -O2 -mcpu=ev6 -DFN=memmove_test [config] -c memmove_param.S -o mm.o
 *        cc -O2 verify_mm_overlap.c mm.o -o v && ./v
 */
#include <stdio.h>
#include <string.h>

extern void *memmove_test(void *, const void *, size_t);

int main(void)
{
	static unsigned char buf[8192], ref[8192], base[8192];
	for (int i = 0; i < 8192; i++) base[i] = (unsigned char)(i*7 + 3);
	int fails = 0;
	for (size_t n = 0; n <= 2000; n += (n > 64 ? 13 : 1)) {
		for (int d = -40; d <= 40; d++) {
			size_t soff = 2048, doff = 2048 + d;
			memcpy(buf, base, sizeof buf);
			memcpy(ref, base, sizeof ref);
			void *r = memmove_test(buf + doff, buf + soff, n);
			memmove(ref + doff, ref + soff, n);
			if (r != buf + doff || memcmp(buf, ref, sizeof buf)) {
				printf("FAIL n=%zu d=%d\n", n, d);
				if (++fails > 10) return 1;
			}
		}
	}
	printf(fails ? "FAILS %d\n" : "overlap OK\n", fails);
	return fails != 0;
}
