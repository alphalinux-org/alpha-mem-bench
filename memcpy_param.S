/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Parametrized memcpy search kernel.  One function per (SRC_PF,DST_PF,DIST);
 * the function name is supplied in FN.  Alignment/tail handling follows the
 * ev6 memcpy; only the 64-byte unrolled loop is parametrized via pf.h.
 *
 *   cc -DFN=mc_... -DSRC_PF=.. -DDST_PF=.. -DDIST=.. -c memcpy_param.S
 *
 * -DUSE_AS_MEMPCPY builds the same kernel as mempcpy, which differs only in
 * returning dest + n, following the glibc convention.
 */
#ifndef FN
#error "define FN (function name)"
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
#define SHAPE 64		/* bytes per loop iteration: 64, 128, or 256 */
#endif
#include "pf.h"

/* copy one 64B line at byte offset O (reuses $1..$7,$22) */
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
#ifdef USE_AS_MEMPCPY
	addq	$16, $18, $0		# mempcpy returns dest + n
#else
	mov	$16, $0			# memcpy returns dest
#endif
	ble	$18, $nomore
	xor	$16, $17, $1
	and	$1, 7, $1

	bne	$1, $misaligned
	and	$16, 7, $1
	beq	$1, $both0
	nop

$head:
	ldbu	$1, 0($17)
	subq	$18, 1, $18
	addq	$17, 1, $17
	stb	$1, 0($16)
	addq	$16, 1, $16
	and	$16, 7, $1
	ble	$18, $nomore
	bne	$1, $head

$both0:
	cmple	$18, 127, $1
	bne	$1, $nounroll
	and	$16, 63, $1
	beq	$1, $dounroll

$headq:
	ldq	$1, 0($17)
	subq	$18, 8, $18
	addq	$17, 8, $17
	nop
	stq	$1, 0($16)
	addq	$16, 8, $16
	and	$16, 63, $1
	bne	$1, $headq

$dounroll:
	cmple	$18, SHAPE-1, $1	# enough for one SHAPE-byte trip?
	bne	$1, $tailq
	nop
	nop

	.align 4
$loopN:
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
	lda	$18, -SHAPE($18)	# count -= SHAPE (lda: SHAPE may exceed 255)
	lda	$17, SHAPE($17)		# src  += SHAPE
	lda	$16, SHAPE($16)		# dest += SHAPE
	cmple	$18, SHAPE-1, $1
	beq	$1, $loopN

$tailq:
$nounroll:
	.align 4
	subq	$18, 8, $18
	blt	$18, $lt8
	nop
	nop

$moveq:
	ldq	$1, 0($17)
	subq	$18, 8, $18
	addq	$17, 8, $17
	nop
	stq	$1, 0($16)
	addq	$16, 8, $16
	bge	$18, $moveq
	nop

$lt8:
	.align 4
	addq	$18, 8, $18
	ble	$18, $nomore
	nop
	nop

$tailb:
	subq	$18, 1, $18
	ldbu	$1, 0($17)
	addq	$17, 1, $17
	nop
	stb	$1, 0($16)
	addq	$16, 1, $16
	bgt	$18, $tailb
	nop
	ret	$31, ($26), 1
	nop
	nop
	nop

$misaligned:
	/* Derive the working dest pointer and its alignment from $16, not from
	   $0.  They are the same for memcpy, but $0 carries dest + n under
	   USE_AS_MEMPCPY.  $16 is still the original dest here, and is free to
	   be used as scratch in $misq once $4 holds it.  */
	mov	$16, $4
	and	$16, 7, $1
	beq	$1, $dest0
	nop

$aligndest:
	ble	$18, $nomore
	ldbu	$1, 0($17)
	subq	$18, 1, $18
	addq	$17, 1, $17
	stb	$1, 0($4)
	addq	$4, 1, $4
	and	$4, 7, $1
	bne	$1, $aligndest

$dest0:
	subq	$18, 8, $18
	blt	$18, $mtail
	ldq_u	$3, 0($17)
	nop

$misq:
	ldq_u	$16, 8($17)
	extql	$3, $17, $3
	extqh	$16, $17, $1
	bis	$3, $1, $1
	subq	$18, 8, $18
	addq	$17, 8, $17
	stq	$1, 0($4)
	mov	$16, $3
	addq	$4, 8, $4
	bge	$18, $misq
	nop
	nop

$mtail:
	addq	$18, 8, $18
	ble	$18, $nomore
	nop
	nop

$misb:
	ldbu	$1, 0($17)
	subq	$18, 1, $18
	addq	$17, 1, $17
	nop
	stb	$1, 0($4)
	addq	$4, 1, $4
	bgt	$18, $misb
	nop

$nomore:
	ret	$31, ($26), 1
	nop
	nop
	nop
	.end FN

	.section .note.GNU-stack,"",@progbits
