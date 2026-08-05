/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Parametrized memchr search kernel.  void *memchr(s,c,n): $16=s $17=c $18=n.
 * Aligned fast path scans SHAPE bytes/iter as quads, using the SWAR zero-byte
 * test (z-L)&~z&H on z = quad XOR cpat to detect any byte == c, OR-accumulated
 * over the block; on a hit, drop to a byte scan from the block base to return
 * the exact pointer.  Unaligned or short -> byte scan.  Prefetches the source
 * (SRC_PF type, DIST lines ahead).  DST_PF unused.
 *   cc -DFN=memchr_test -DSRC_PF=.. -DDIST=.. -DSHAPE=.. -c memchr_param.S
 */
#ifndef FN
#error "define FN"
#endif
#ifndef SRC_PF
#define SRC_PF 0
#endif
#ifndef DST_PF
#define DST_PF 0
#endif
#ifndef DIST
#define DIST 6
#endif
#ifndef SHAPE
#define SHAPE 64
#endif
#include "pf.h"

/* z = quad XOR cpat ; haszero = (z-L) & ~z & H ; OR into $5 */
#define CHRQ(O) \
	ldq $3,(O)($16); xor $3,$19,$3; subq $3,$21,$4; \
	bic $4,$3,$4; and $4,$22,$4; or $5,$4,$5
#define CHRLINE(B) \
	CHRQ((B)+0); CHRQ((B)+8); CHRQ((B)+16); CHRQ((B)+24); \
	CHRQ((B)+32); CHRQ((B)+40); CHRQ((B)+48); CHRQ((B)+56)

	.arch ev6
	.set noreorder
	.set noat
	.globl FN
	.ent FN
FN:
	.frame $30,0,$26,0
	.prologue 0

	mov	$31, $0
	beq	$18, $ret		# n==0 -> NULL

	and	$17, 0xff, $20		# search byte
	mov	$20, $19		# build cpat = byte replicated x8
	sll	$19, 8, $3
	or	$19, $3, $19
	sll	$19, 16, $3
	or	$19, $3, $19
	sll	$19, 32, $3
	or	$19, $3, $19
	lda	$21, 1($31)		# build L = 0x0101010101010101
	sll	$21, 8, $3
	or	$21, $3, $21
	sll	$21, 16, $3
	or	$21, $3, $21
	sll	$21, 32, $3
	or	$21, $3, $21
	sll	$21, 7, $22		# H = L << 7 = 0x8080808080808080

	and	$16, 7, $1
	bne	$1, $bytewise		# not 0mod8 -> byte scan
	cmple	$18, SHAPE-1, $1
	bne	$1, $bytewise

	.align 4
$loop:
	RPF($16,0)
#if SHAPE >= 128
	RPF($16,64)
#endif
#if SHAPE >= 256
	RPF($16,128)
	RPF($16,192)
#endif
	mov	$31, $5
	CHRLINE(0)
#if SHAPE >= 128
	CHRLINE(64)
#endif
#if SHAPE >= 256
	CHRLINE(128)
	CHRLINE(192)
#endif
	bne	$5, $bytewise		# hit in this block: locate by bytes from base
	lda	$16, SHAPE($16)
	lda	$18, -SHAPE($18)
	cmple	$18, SHAPE-1, $1
	beq	$1, $loop

$bytewise:
	beq	$18, $ret
$bl:
	ldbu	$3, 0($16)
	cmpeq	$3, $20, $1
	bne	$1, $found
	lda	$16, 1($16)
	subq	$18, 1, $18
	bne	$18, $bl
	mov	$31, $0			# not found -> NULL
	ret	$31, ($26), 1
$found:
	mov	$16, $0
$ret:
	ret	$31, ($26), 1
	.end FN

	.section .note.GNU-stack,"",@progbits
