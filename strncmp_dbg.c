/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Find inputs where strncmp_impl misbehaves vs reference. SIGALRM catches hangs. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <unistd.h>

extern long strncmp_impl(const char *, const char *, unsigned long);

static int refcmp(const char *a, const char *b, unsigned long n){
    for (unsigned long i=0;i<n;i++){
        unsigned char x=a[i],y=b[i];
        if (x!=y) return (x<y)?-1:1;
        if (x==0) return 0;
    }
    return 0;
}
static int sgn(long v){ return v<0?-1:(v>0?1:0); }

static const char *cur_a,*cur_b; static unsigned long cur_n; static int cur_al,cur_bl,cur_len;
static void onalrm(int s){ (void)s; fprintf(stderr,"HANG a_align=%d b_align=%d len=%d n=%lu\n",cur_al,cur_bl,cur_len,cur_n); _exit(2); }

#define A 4096
static char ba[A+64] __attribute__((aligned(64)));
static char bb[A+64] __attribute__((aligned(64)));

int main(void){
    signal(SIGALRM,onalrm);
    int lens[]={0,1,2,3,4,5,7,8,9,15,16,17,23,24,31,32,33,48,64,100};
    unsigned long ns[]={0,1,2,3,4,5,7,8,9,15,16,17,31,32,33,64,100,1000};
    int bad=0;
    for (int aa=0; aa<8; aa++) for (int ab=0; ab<8; ab++)
    for (unsigned li=0; li<sizeof(lens)/sizeof(int); li++){
        int len=lens[li];
        char *sa=ba+aa, *sb=bb+ab;
        memset(sa,'x',len); sa[len]=0;
        memset(sb,'x',len); sb[len]=0;
        /* also a few mismatch variants */
        for (int mode=0; mode<4; mode++){
            memset(sa,'x',len); sa[len]=0;
            memset(sb,'x',len); sb[len]=0;
            if (mode==1 && len>0) sb[len/2]='y';      /* mismatch mid */
            if (mode==2 && len>1) sb[len-1]='y';       /* mismatch end */
            if (mode==3 && len>0) sa[len-1]='z';       /* mismatch end other dir */
            for (unsigned ni=0; ni<sizeof(ns)/sizeof(ns[0]); ni++){
                unsigned long n=ns[ni];
                cur_a=sa;cur_b=sb;cur_n=n;cur_al=aa;cur_bl=ab;cur_len=len;
                alarm(2);
                long got=strncmp_impl(sa,sb,n);
                alarm(0);
                int want=refcmp(sa,sb,n);
                if (sgn(got)!=want){
                    printf("WRONG a_al=%d b_al=%d len=%d mode=%d n=%lu got=%ld(%d) want=%d\n",
                           aa,ab,len,mode,n,got,sgn(got),want);
                    if (++bad>40){ printf("...stop\n"); return 1; }
                }
            }
        }
    }
    /* Long strings + huge n (incl SIZE_MAX), all alignments. */
    int longlens[]={120,200,255,256,500,1000,2000};
    unsigned long bign[]={120,256,1000,2000,4000,0xffffffffffffffffUL,0x8000000000000000UL};
    for (int aa=0; aa<8; aa++) for (int ab=0; ab<8; ab++)
    for (unsigned li=0; li<sizeof(longlens)/sizeof(int); li++){
        int len=longlens[li]; if (aa+len+1>A||ab+len+1>A) continue;
        for (int mode=0;mode<3;mode++){
            char *sa=ba+aa,*sb=bb+ab;
            memset(sa,'x',len); sa[len]=0;
            memset(sb,'x',len); sb[len]=0;
            if (mode==1) sb[len-1]='y';
            if (mode==2) sb[len/2]='y';
            for (unsigned ni=0; ni<sizeof(bign)/sizeof(bign[0]); ni++){
                unsigned long n=bign[ni];
                cur_a=sa;cur_b=sb;cur_n=n;cur_al=aa;cur_bl=ab;cur_len=len;
                alarm(3);
                long got=strncmp_impl(sa,sb,n);
                alarm(0);
                int want=refcmp(sa,sb,n);
                if (sgn(got)!=want){
                    printf("WRONG(long) a_al=%d b_al=%d len=%d mode=%d n=%lu got=%ld(%d) want=%d\n",
                           aa,ab,len,mode,n,got,sgn(got),want);
                    if (++bad>40) return 1;
                }
            }
        }
    }
    printf(bad?"BAD=%d\n":"ALL OK\n",bad);
    return bad?1:0;
}
