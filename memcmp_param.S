/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Parametrized memcmp search kernel.  int memcmp(s1,s2,n): $16=s1 $17=s2 $18=n.
 * Aligned fast path: compare SHAPE bytes/iter as quads, OR-accumulating the
 * xors; on any difference in a block, drop to a byte compare from the block
 * base to return the correct sign.  Unaligned or short -> byte compare.
 * Prefetches BOTH read streams (SRC_PF type, DIST lines ahead).  DST_PF unused.
 *   cc -DFN=memcmp_test -DSRC_PF=.. -DDIST=.. -DSHAPE=.. -c memcmp_param.S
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

#define CMPQ(O) \
	ldq $3,(O)($16); ldq $4,(O)($17); xor $3,$4,$6; or $5,$6,$5
#define CMPLINE(B) \
	CMPQ((B)+0); CMPQ((B)+8); CMPQ((B)+16); CMPQ((B)+24); \
	CMPQ((B)+32); CMPQ((B)+40); CMPQ((B)+48); CMPQ((B)+56)

	.arch ev6
	.set noreorder
	.set noat
	.globl FN
	.ent FN
FN:
	.frame $30,0,$26,0
	.prologue 0

	mov	$31, $0
	beq	$18, $ret
	xor	$16, $17, $1
	and	$1, 7, $1
	bne	$1, $bytewise		# different alignment -> byte compare
	and	$16, 7, $1
	bne	$1, $bytewise		# not 0mod8 -> byte compare
	cmple	$18, SHAPE-1, $1
	bne	$1, $bytewise		# too short for a block

	.align 4
$loop:
	RPF($16,0)
	RPF($17,0)
#if SHAPE >= 128
	RPF($16,64)
	RPF($17,64)
#endif
#if SHAPE >= 256
	RPF($16,128)
	RPF($17,128)
	RPF($16,192)
	RPF($17,192)
#endif
	mov	$31, $5
	CMPLINE(0)
#if SHAPE >= 128
	CMPLINE(64)
#endif
#if SHAPE >= 256
	CMPLINE(128)
	CMPLINE(192)
#endif
	bne	$5, $bytewise		# diff in this block: locate by bytes from base
	lda	$16, SHAPE($16)
	lda	$17, SHAPE($17)
	lda	$18, -SHAPE($18)
	cmple	$18, SHAPE-1, $1
	beq	$1, $loop

$bytewise:
	beq	$18, $ret
$bl:
	ldbu	$3, 0($16)
	ldbu	$4, 0($17)
	subq	$3, $4, $0
	bne	$0, $ret
	lda	$16, 1($16)
	lda	$17, 1($17)
	subq	$18, 1, $18
	bne	$18, $bl
	mov	$31, $0
$ret:
	ret	$31, ($26), 1
	.end FN

	.section .note.GNU-stack,"",@progbits
