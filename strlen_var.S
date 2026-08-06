/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* strlen variants for EV6/EV7 tuning.  Select with -DVAR=N [-DPF=bytes].
 * Exports strlen_impl.  Alignment preamble identical to glibc current asm.
 *   VAR 0 = baseline (glibc current: 8B/iter)
 *   VAR 1 = 2x unroll (16B/iter)
 *   VAR 2 = 4x unroll (32B/iter)
 *   VAR 3 = baseline + lds $f31 prefetch PF ahead
 *   VAR 4 = 2x unroll + prefetch
 *   VAR 5 = 4x unroll + prefetch
 *   VAR 6 = hybrid: scalar step until 32-aligned, then the 4x unrolled loop
 *
 * VAR 6 and the cttz-based tail need CIX, so build for ev67.
 *
 * PAGE SAFETY: VAR 2, 5 and 6 are NOT usable as a libc strlen.  The 4x loop
 * loads four quads unconditionally, so it reads up to 32 bytes past the quad
 * holding the terminating null and faults when the string ends near the end of
 * a mapped page.  strlen_bench.c's guard test catches this, and all three do
 * segfault on EV68 and under qemu-alpha.  They are kept because they bound what
 * a 32B/iteration loop could buy; making one shippable needs the page-crossing
 * guard that VAR 1 and 4 already have (16-byte-aligned 16-byte blocks).
 */
	.arch ev6
	.set noreorder
	.set noat

#ifndef VAR
#define VAR 0
#endif
#ifndef PF
#define PF 256
#endif

	.globl strlen_impl
	.ent strlen_impl
strlen_impl:
	.frame $30, 0, $26, 0
	.prologue 0

	ldq_u	$1, 0($16)
	lda	$2, -1($31)
	insqh	$2, $16, $2
	andnot	$16, 7, $0

	or	$2, $1, $1
	cmpbge	$31, $1, $2
	bne	$2, $found0

#if VAR == 0 || VAR == 3
$loop:	ldq	$1, 8($0)
#if VAR == 3
	lds	$f31, PF($0)
#endif
	addq	$0, 8, $0
	cmpbge	$31, $1, $2
	beq	$2, $loop
$found0:
	cttz	$2, $3
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)

#elif VAR == 1 || VAR == 4
	# page-safe 2x: load 16-byte-aligned 16-byte blocks (never cross a page),
	# but never re-read quad[base] (its bytes before $16 are unmasked here).
	and	$0, 8, $2
	bne	$2, $skip		# base&8: base+8 is 16-aligned, no scalar step
	ldq	$1, 8($0)		# base 16-aligned: scalar-check quad[base+8]
	cmpbge	$31, $1, $4
	bne	$4, $found_q1
	lda	$0, 16($0)		# $0 = base+16 (16-aligned), 2 quads checked
	br	$31, $loop
$skip:	lda	$0, 8($0)		# $0 = base+8 (16-aligned), quad[base] checked
$loop:	ldq	$1, 0($0)		# lo quad @ $0  (unchecked, 16-aligned block)
	ldq	$4, 8($0)		# hi quad @ $0+8
#if VAR == 4
	lds	$f31, PF($0)
#endif
	addq	$0, 16, $0
	cmpbge	$31, $1, $2	# lo mask (quad @ $0-16)
	cmpbge	$31, $4, $5	# hi mask (quad @ $0-8)
	or	$2, $5, $6
	beq	$6, $loop
	bne	$2, $lo
	cttz	$5, $3		# hi @ $0-8
	subq	$0, 8, $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$lo:	cttz	$2, $3
	subq	$0, 16, $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$found_q1:				# NUL in quad[base+8]; $0 still = base
	cttz	$4, $3
	addq	$0, 8, $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$found0:
	cttz	$2, $3
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)

#elif VAR == 2 || VAR == 5
$loop:	ldq	$1, 8($0)
	ldq	$4, 16($0)
	ldq	$5, 24($0)
	ldq	$6, 32($0)
#if VAR == 5
	lds	$f31, PF($0)
#endif
	addq	$0, 32, $0
	cmpbge	$31, $1, $2	# q0 @ $0-24
	cmpbge	$31, $4, $7	# q1 @ $0-16
	cmpbge	$31, $5, $8	# q2 @ $0-8
	cmpbge	$31, $6, $19	# q3 @ $0
	or	$2, $7, $20
	or	$8, $19, $21
	or	$20, $21, $22
	beq	$22, $loop
	# locate: check q0..q3 in order
	bne	$2, $blk0
	bne	$7, $blk1
	bne	$8, $blk2
	cttz	$19, $3		# q3 @ $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$blk2:	cttz	$8, $3
	subq	$0, 8, $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$blk1:	cttz	$7, $3
	subq	$0, 16, $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$blk0:	cttz	$2, $3
	subq	$0, 24, $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$found0:
	cttz	$2, $3
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
#elif VAR == 6
	/* hybrid: scalar-step (cheap, exits short strings) until 32-aligned,
	   then 4x-unrolled 32B loop for the long tail. */
$pre:	ldq	$1, 8($0)
	addq	$0, 8, $0
	cmpbge	$31, $1, $2
	bne	$2, $found0		# NUL in this quad (@ $0), mask $2
	and	$0, 31, $7
	bne	$7, $pre		# until $0 is 32-aligned (quad[$0] just checked)
$loop:	ldq	$1, 8($0)		# quad[$0] known clean; load next 4 quads
	ldq	$4, 16($0)
	ldq	$5, 24($0)
	ldq	$6, 32($0)
	addq	$0, 32, $0
	cmpbge	$31, $1, $2		# q0 @ $0-24
	cmpbge	$31, $4, $7		# q1 @ $0-16
	cmpbge	$31, $5, $8		# q2 @ $0-8
	cmpbge	$31, $6, $19		# q3 @ $0
	or	$2, $7, $20
	or	$8, $19, $21
	or	$20, $21, $22
	beq	$22, $loop
	bne	$2, $blk0
	bne	$7, $blk1
	bne	$8, $blk2
	cttz	$19, $3
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$blk2:	cttz	$8, $3
	subq	$0, 8, $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$blk1:	cttz	$7, $3
	subq	$0, 16, $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$blk0:	cttz	$2, $3
	subq	$0, 24, $0
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
$found0:
	cttz	$2, $3
	addq	$0, $3, $0
	subq	$0, $16, $0
	ret	$31, ($26)
#else
#error "bad VAR"
#endif
	.end strlen_impl

	.section .note.GNU-stack,"",@progbits
