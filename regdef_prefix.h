/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Stand-in for glibc's <sys/regdef.h>, so that assembly written against the
   glibc register names can be built outside a glibc tree.  Only the names
   used by the routines in this repository are defined.  */

#define v0 $0
#define t0 $1
#define t1 $2
#define t2 $3
#define t3 $4
#define t4 $5
#define t5 $6
#define t6 $7
#define t7 $8
#define a0 $16
#define a1 $17
#define a2 $18
#define t8 $22
#define t9 $23
#define t10 $24
#define t11 $25
#define ra $26
#define zero $31
