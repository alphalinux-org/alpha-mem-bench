/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Copyright (C) 2026 Free Software Foundation, Inc.
   This file is part of the GNU C Library.

   The GNU C Library is free software; you can redistribute it and/or
   modify it under the terms of the GNU Lesser General Public
   License as published by the Free Software Foundation; either
   version 2.1 of the License, or (at your option) any later version.

   The GNU C Library is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
   Lesser General Public License for more details.

   You should have received a copy of the GNU Lesser General Public
   License along with the GNU C Library.  If not, see
   <https://www.gnu.org/licenses/>.  */

/* Compare no more than a2 bytes of the two null-terminated strings a0 and
   a1.  Word-at-a-time, mirroring the generic implementation: a short byte
   prefix aligns s1, then an aligned (or shift-merged unaligned) word loop
   runs to the terminating null or the byte limit.  Uses BWX (ldbu) and
   cttz, so this lives under alphaev67.

   In glibc this includes <sys/regdef.h>; here that header is stood in for
   by regdef_prefix.h so the file assembles standalone against the
   benchmark harness.  */

#include "regdef_prefix.h"

	.arch ev67
	.set noreorder
	.set noat

	.globl strncmp_impl
	.ent strncmp_impl
strncmp_impl:
	.prologue 0

	beq	a2, $ret0		# n == 0 -> equal

	/* Byte prefix: bring a0 up to an 8-byte boundary, but no more than n
	   bytes.  Handles short strings entirely and removes the need for a
	   leading-garbage mask in the word loops.  */
	negq	a0, t0			# -a0
	and	t0, 7, t0		# (-a0) & 7 = bytes to alignment
	cmpult	a2, t0, t1		# n < that?
	cmovne	t1, a2, t0		# t0 = min(align, n)
	beq	t0, $aligned_entry

$pfx:
	ldbu	t2, 0(a0)		# s1 byte
	ldbu	t3, 0(a1)		# s2 byte
	subq	t2, t3, v0		# c1 - c2
	bne	v0, $done		# differ -> return c1 - c2
	beq	t2, $ret0		# null  -> equal
	addq	a0, 1, a0
	addq	a1, 1, a1
	subq	a2, 1, a2		# n--
	subq	t0, 1, t0
	bne	t0, $pfx
	beq	a2, $ret0		# all n consumed in the prefix

$aligned_entry:
	ldq	t0, 0(a0)		# w1 (a0 is now aligned)
	addq	a0, 8, a0
	and	a1, 7, t4		# ofs = s2 misalignment
	bne	t4, $unaligned

	/* s1 and s2 are co-aligned.  w1 == w2 and no null => advance.  */
	ldq	t1, 0(a1)		# w2
	addq	a1, 8, a1
$a_loop:
	cmpeq	t0, t1, t2		# w1 == w2 ?
	beq	t2, $final		# difference -> resolve
	cmpule	a2, 8, t2		# n <= 8 ?
	bne	t2, $final		# last word -> resolve under the limit
	cmpbge	zero, t0, t2		# null in this (equal) word ?
	bne	t2, $ret0		# equal and terminated
	subq	a2, 8, a2		# n -= 8
	ldq	t0, 0(a0)		# next words (string continues, mapped)
	addq	a0, 8, a0
	ldq	t1, 0(a1)
	addq	a1, 8, a1
	br	$a_loop

	/* final_cmp(w1=t0, w2=t1, n=a2): index the first byte that differs or
	   is null; if it is at or beyond the limit the strings are equal.  */
$final:
	xor	t0, t1, t2		# bytes that differ (nonzero)
	cmpbge	zero, t2, t3		# bits set iff bytes are equal
	cmpbge	zero, t0, t4		# bits set iff w1 byte is null
	ornot	t4, t3, t5		# stop bytes = null | (not equal)
	and	t5, 0xff, t5		# keep the eight byte flags
	cttz	t5, t6			# index of first stop byte (64 if none)
	cmpule	a2, t6, t7		# limit <= index ?
	bne	t7, $ret0		# yes -> within limit all equal
	extbl	t0, t6, t8		# c1
	extbl	t1, t6, t9		# c2
	subq	t8, t9, v0		# c1 - c2
	ret

$ret0:
	mov	zero, v0
$done:
	ret

	/* s2 is misaligned by t4 bytes relative to s1.  Assemble each
	   s1-aligned s2 word from two ldq_u halves (extql low | extqh high),
	   tracking the byte limit.  Loads of the look-ahead word are gated by
	   the current word being clean, so we never read past the null onto an
	   unmapped page.  */
	.align 3
$unaligned:
	ldq_u	t1, 0(a1)		# w2a (first partial of s2)
	addq	a1, 8, a1
	extql	t1, t4, t5		# low bytes, shifted to position 0
	lda	t6, -1
	extqh	t6, t4, t6		# 0xff fill for the not-yet-read high bytes
	or	t5, t6, t2		# w2 (high bytes forced nonzero)
	subq	zero, t4, t7
	addq	t7, 8, t7		# t7 = 8 - ofs  (real bytes in this partial)
	cmpbge	zero, t2, t8		# null already in the first partial ?
	bne	t8, $u_final
	cmpult	t7, a2, t8		# n > (8 - ofs) ?
	beq	t8, $u_final		# no -> what we have is enough

$u_loop:
	ldq_u	t3, 0(a1)		# w2b (next high bits of s2)
	addq	a1, 8, a1
	extql	t1, t4, t5		# low bits from w2a
	extqh	t3, t4, t6		# high bits from w2b
	or	t5, t6, t2		# w2 assembled, aligned to w1
	cmpule	a2, 8, t8		# n <= 8 ?
	bne	t8, $u_final
	cmpeq	t0, t2, t8		# w1 == w2 ?
	beq	t8, $u_final		# difference
	subq	a2, 8, a2		# n -= 8
	cmpbge	zero, t3, t8		# null in the look-ahead word ?
	bne	t8, $u_break
	cmpule	a2, t7, t8		# n <= (8 - ofs) ?
	bne	t8, $u_break
	ldq	t0, 0(a0)		# w1 = next s1 word
	addq	a0, 8, a0
	mov	t3, t1			# w2a = w2b
	br	$u_loop

$u_break:
	cmpbge	zero, t0, t8		# null in the current s1 word ?
	bne	t8, $ret0		# equal and s1 terminated
	ldq	t0, 0(a0)		# final s1 word
	addq	a0, 8, a0
	extql	t3, t4, t2		# w2 = remaining low bits (high = 0)

$u_final:
	mov	t2, t1			# put w2 where $final expects it
	br	$final

	.end strncmp_impl

	.section .note.GNU-stack,"",@progbits
