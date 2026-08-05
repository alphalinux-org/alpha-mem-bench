/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* rpcc-timed strlen harness. Hot (in-cache). Run pinned to one CPU.
 * Sweeps lengths x leading-alignment. Min cycles/call over reps.
 * Build per variant: cc -O2 -mcpu=ev67 -DVAR=N strlen_var.S strlen_bench.c
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <sys/mman.h>
#include <unistd.h>

extern unsigned long strlen_impl(const char *);

/* Place a string so its NUL sits at every offset in the last bytes of a
   mapped page, with the next page PROT_NONE.  Any over-read faults. */
static int guard_test(void){
    long pg = sysconf(_SC_PAGESIZE);
    char *m = mmap(NULL, 2*pg, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0);
    if (m == MAP_FAILED){ perror("mmap"); return 1; }
    if (mprotect(m+pg, pg, PROT_NONE)){ perror("mprotect"); return 1; }
    for (int tail=1; tail<=80; tail++){           /* NUL at pg-tail */
        for (int len=0; len<=80; len++){
            char *nul = m + pg - tail;
            char *s = nul - len;
            if (s < m) continue;
            memset(s, 'x', len);
            *nul = 0;
            unsigned long r = strlen_impl(s);
            if (r != (unsigned long)len){
                printf("GUARD FAIL tail=%d len=%d got=%lu\n", tail, len, r);
                return 1;
            }
        }
    }
    munmap(m, 2*pg);
    return 0;
}

static inline unsigned int rpcc(void){ unsigned long t; __asm__ __volatile__("rpcc %0":"=r"(t)); return (unsigned int)t; }

#define ARENA (1<<20)
static char buf[ARENA + 64] __attribute__((aligned(64)));

static const int lens[] = {1,3,5,7,8,15,16,31,32,63,64,127,255,511,1023,2047,4095,8191,16383,65535};
#define NL (int)(sizeof(lens)/sizeof(lens[0]))

int main(int argc, char **argv){
    int reps = argc>1 ? atoi(argv[1]) : 4000;
    if (guard_test()) return 1;
    /* verify correctness first */
    for (int a=0;a<8;a++) for (int li=0; li<NL; li++){
        int n=lens[li]; char *s=buf+a; memset(s,'x',n); s[n]=0;
        unsigned long r=strlen_impl(s);
        if (r!=(unsigned long)n){ printf("FAIL a=%d n=%d got=%lu\n",a,n,r); return 1; }
    }
    printf("# align len cyc_per_call\n");
    for (int a=0;a<8;a++){
        for (int li=0; li<NL; li++){
            int n=lens[li]; char *s=buf+a;
            memset(s,'x',n); s[n]=0;
            volatile unsigned long sink=0;
            /* warm */
            for (int i=0;i<64;i++) sink+=strlen_impl(s);
            unsigned int best=~0u;
            for (int r=0;r<reps;r++){
                unsigned int t0=rpcc();
                sink+=strlen_impl(s);
                sink+=strlen_impl(s);
                sink+=strlen_impl(s);
                sink+=strlen_impl(s);
                unsigned int dt=(rpcc()-t0)&0xffffffffu;
                if (dt<best) best=dt;
            }
            printf("%d %d %.2f\n", a, n, best/4.0);
            (void)sink;
        }
    }
    return 0;
}
