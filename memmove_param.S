/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Parametrized memmove search kernel.  void *memmove(dst,src,n):
 * $16=dst $17=src $18=n -> $0=dst.  Forward (no overlap or dst before src) uses
 * the memcpy bulk loop with prefetch (SRC_PF/DST_PF, DIST, SHAPE); the rare
 * overlapping case (src < dst < src+n) copies backward byte-by-byte (correct,
 * not perf-tuned).  Forward unaligned (src,dst differ mod 8) -> forward bytes.
 *   cc -DFN=memmove_test -DSRC_PF=.. -DDST_PF=.. -DDIST=.. -DSHAPE=.. -c memmove_param.S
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

#define COPY8(O) \
	ldq $1,(O)+0($17); ldq $2,(O)+8($17); ldq $3,(O)+16($17); ldq $4,(O)+24($17); \
	ldq $5,(O)+32($17); ldq $6,(O)+40($17); ldq $7,(O)+48($17); ldq $22,(O)+56($17); \
	stq $1,(O)+0($16); stq $2,(O)+8($16); stq $3,(O)+16($16); stq $4,(O)+24($16); \
	stq $5,(O)+32($16); stq $6,(O)+40($16); stq $7,(O)+48($16); stq $22,(O)+56($16)

	.arch ev6
	.set noreorder
	.set noat
	.globl FN
	.ent FN
FN:
	.frame $30,0,$26,0
	.prologue 0

	DST_PF_INIT
	mov	$16, $0
	ble	$18, $ret
	subq	$16, $17, $1		# dst - src
	cmpult	$1, $18, $2		# (dst-src) < n unsigned -> overlapping, copy back
	bne	$2, $backward

	xor	$16, $17, $1
	and	$1, 7, $1
	bne	$1, $fbyte		# src,dst differ mod8 -> forward byte copy
	and	$16, 7, $1
	beq	$1, $faligned

$fhead:					# byte-align dst to 0mod8
	ldbu	$3, 0($17)
	stb	$3, 0($16)
	lda	$17, 1($17)
	lda	$16, 1($16)
	subq	$18, 1, $18
	ble	$18, $ret
	and	$16, 7, $1
	bne	$1, $fhead

$faligned:
	cmple	$18, SHAPE-1, $1
	bne	$1, $fquad
	nop

	.align 4
$floop:
	SRC_PF_AT(0)
	DST_PF_AT(0)
#if SHAPE >= 128
	SRC_PF_AT(64)
	DST_PF_AT(64)
#endif
#if SHAPE >= 256
	SRC_PF_AT(128)
	DST_PF_AT(128)
	SRC_PF_AT(192)
	DST_PF_AT(192)
#endif
	COPY8(0)
#if SHAPE >= 128
	COPY8(64)
#endif
#if SHAPE >= 256
	COPY8(128)
	COPY8(192)
#endif
	lda	$17, SHAPE($17)
	lda	$16, SHAPE($16)
	lda	$18, -SHAPE($18)
	cmple	$18, SHAPE-1, $1
	beq	$1, $floop

$fquad:
	subq	$18, 8, $18
	blt	$18, $fbytetail
$fq:
	ldq	$3, 0($17)
	stq	$3, 0($16)
	lda	$17, 8($17)
	lda	$16, 8($16)
	subq	$18, 8, $18
	bge	$18, $fq

$fbytetail:
	addq	$18, 8, $18
	ble	$18, $ret
$fbyte:
	ldbu	$3, 0($17)
	stb	$3, 0($16)
	lda	$17, 1($17)
	lda	$16, 1($16)
	subq	$18, 1, $18
	bne	$18, $fbyte
	ret	$31, ($26), 1

$backward:				# copy high->low, byte by byte
	addq	$17, $18, $17
	addq	$16, $18, $16
$bb:
	lda	$17, -1($17)
	lda	$16, -1($16)
	ldbu	$3, 0($17)
	stb	$3, 0($16)
	subq	$18, 1, $18
	bne	$18, $bb

$ret:
	ret	$31, ($26), 1
	.end FN

	.section .note.GNU-stack,"",@progbits
