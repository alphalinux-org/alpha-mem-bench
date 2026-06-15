/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Prefetch-type encodings for the parametrized mem* search kernels.
 *
 * Alpha prefetch hints (see Architecture Handbook / 21264 HRM):
 *   PF_R    ldl  $31, off(base)   normal read prefetch        (ReadBlk)
 *   PF_M    lds  $f31, off(base)  prefetch with modify intent (ReadBlkMod)
 *   PF_MEN  ldt  $f31, off(base)  modify intent, evict next   (ReadBlkModEN)
 *   PF_WH   wh64 (addr)           write hint, no read         (write-only)
 *   PF_WHEN wh64en (addr)         write hint, evict next
 *
 * PF_R/M/MEN are reads only -> safe to run past the end of the region.
 * PF_WH/WHEN write the line -> destination only, and clamped per line so
 * they never touch memory past the end of the copy.
 *
 * The *_AT(o) macros prefetch the line at DIST*64 + o bytes ahead, so a
 * multi-line loop body can keep one prefetch per 64B line.  $18 holds bytes
 * remaining at loop top; $1,$2 are scratch (clobbered before the load/store
 * block reloads them).
 *
 * Kernels must emit DST_PF_INIT once at entry; for the wh64 classes it parks a
 * dead-line pointer in $23 (see DST_PF_AT below), and is empty otherwise.
 */
#define PF_NONE 0
#define PF_R    1
#define PF_M    2
#define PF_MEN  3
#define PF_WH   4
#define PF_WHEN 5

/* ---- read-class prefetch on an arbitrary base register ----
 * RPF(base,o) prefetches the line DIST*64+o bytes ahead of base.  Used for the
 * source stream(s) of memcpy/memmove/memcmp/memchr.  wh64/wh64en rejected. */
#if   SRC_PF == PF_NONE
# define RPF(base,o)
#elif SRC_PF == PF_R
# define RPF(base,o)	ldl  $31, (DIST*64+(o))(base)
#elif SRC_PF == PF_M
# define RPF(base,o)	lds  $f31, (DIST*64+(o))(base)
#elif SRC_PF == PF_MEN
# define RPF(base,o)	ldt  $f31, (DIST*64+(o))(base)
#else
# error "SRC_PF: wh64/wh64en are write hints, invalid on a read stream"
#endif
/* memcpy/memmove source lives in $17 */
#define SRC_PF_AT(o)	RPF($17, o)

/* ---- destination ---- */
#if   DST_PF == PF_NONE
# define DST_PF_INIT
# define DST_PF_AT(o)
#elif DST_PF == PF_R
# define DST_PF_INIT
# define DST_PF_AT(o)	ldl  $31, (DIST*64+(o))($16)
#elif DST_PF == PF_M
# define DST_PF_INIT
# define DST_PF_AT(o)	lds  $f31, (DIST*64+(o))($16)
#elif DST_PF == PF_MEN
# define DST_PF_INIT
# define DST_PF_AT(o)	ldt  $f31, (DIST*64+(o))($16)
#elif DST_PF == PF_WH || DST_PF == PF_WHEN
# if DST_PF == PF_WH
#  define DST_WH_OP(r)	wh64  (r)
# else
#  define DST_WH_OP(r)	wh64en (r)
# endif
   /* wh64 destroys the whole 64B line containing the address, so the hint is
    * only safe while the entire line lies inside the destination.  The far
    * address dst+DIST*64+o can never reach back before dst (DIST>=1 => the
    * line starts at most 56 bytes earlier, well past dst), and $18 >= the
    * hint's end keeps it inside, so the guarded case is safe as written.
    *
    * When it would overrun we must NOT fall back to the current dst line:
    * $16 is only 8-byte aligned here, so wh64 ($16) would destroy up to 56
    * already-written bytes ahead of it.  Redirect to a dead 64B line below
    * sp instead, parked in $23 by DST_PF_INIT.  These kernels are leaves and
    * the harness installs no signal handlers, so nothing else owns it.  */
# define DST_PF_INIT	lda $23, -64($30)
# define DST_PF_AT(o) \
	lda   $1, (DIST*64+(o))($16); \
	lda   $2, -((DIST*64)+(o)+64)($18); \
	cmovlt $2, $23, $1; \
	DST_WH_OP($1)
#else
# error "DST_PF: unknown prefetch type"
#endif
