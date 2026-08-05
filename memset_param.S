/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Parametrized memset search kernel.  One function per (DST_PF,DIST); the
 * name is supplied in FN.  SRC_PF is forced to none (memset has no source).
 * Keeps dest in $16 and bytes-remaining in $18 in the loop so pf.h applies.
 *
 *   cc -DFN=ms_... -DDST_PF=.. -DDIST=.. -c memset_param.S
 */
#ifndef FN
#error "define FN (function name)"
#endif
/* memset has no source stream, so a -DSRC_PF= from the caller is ignored
   rather than warned about.  */
#undef SRC_PF
#define SRC_PF 0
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

/* store one 64B line of $17 at byte offset O */
#define STORE8(O) \
	stq $17,(O)+0($16); stq $17,(O)+8($16); stq $17,(O)+16($16); stq $17,(O)+24($16); \
	stq $17,(O)+32($16); stq $17,(O)+40($16); stq $17,(O)+48($16); stq $17,(O)+56($16)

	.arch ev6
	.set noreorder
	.set noat

	.globl FN
	.ent FN
FN:
	.frame $30,0,$26,0
	.prologue 0

	DST_PF_INIT
	mov	$16, $0			# return value = original dest
	ble	$18, $done

	/* replicate the low byte of $17 across all 8 bytes */
	and	$17, 0xff, $17
	sll	$17, 8, $1
	or	$17, $1, $17
	sll	$17, 16, $1
	or	$17, $1, $17
	sll	$17, 32, $1
	or	$17, $1, $17

$alignhead:
	and	$16, 7, $1		# dest 0mod8 yet?
	beq	$1, $aligned
	stb	$17, 0($16)
	subq	$18, 1, $18
	addq	$16, 1, $16
	bgt	$18, $alignhead
	ble	$18, $done

$aligned:
	cmple	$18, SHAPE-1, $1	# enough for one SHAPE-byte trip?
	bne	$1, $quads
	nop
	nop

	.align 4
$loopN:
	DST_PF_AT(0)
#if SHAPE >= 128
	DST_PF_AT(64)
#endif
#if SHAPE >= 256
	DST_PF_AT(128)
	DST_PF_AT(192)
#endif
	STORE8(0)
#if SHAPE >= 128
	STORE8(64)
#endif
#if SHAPE >= 256
	STORE8(128)
	STORE8(192)
#endif
	lda	$18, -SHAPE($18)	# count -= SHAPE (lda: SHAPE may exceed 255)
	lda	$16, SHAPE($16)		# dest += SHAPE
	cmple	$18, SHAPE-1, $1
	beq	$1, $loopN

$quads:
	.align 4
	subq	$18, 8, $18
	blt	$18, $lt8
	nop
	nop

$moveq:
	stq	$17, 0($16)
	subq	$18, 8, $18
	addq	$16, 8, $16
	bge	$18, $moveq

$lt8:
	addq	$18, 8, $18
	ble	$18, $done
	nop
	nop

$tailb:
	stb	$17, 0($16)
	subq	$18, 1, $18
	addq	$16, 1, $16
	bgt	$18, $tailb

$done:
	ret	$31, ($26), 1
	nop
	nop
	nop
	.end FN

	.section .note.GNU-stack,"",@progbits
