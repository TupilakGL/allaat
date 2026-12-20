#include "dfa.h"
#include "kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
static unsigned long long rs=88172645463325252ULL;
static unsigned long long rnd(){rs^=rs<<13;rs^=rs>>7;rs^=rs<<17;return rs;}
int main(int argc,char**argv){
    Dfa*d=dfa_read(argv[1]);
    int fd=open(argv[2],O_RDONLY); struct stat st; fstat(fd,&st);
    const uint8_t*buf=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
    Kal k; kal_open(&k,buf,st.st_size);
    long mismatch=0, tested=0, accepted=0;
    char w[256];
    /* 1. random walks through the reference automaton (valid-ish strings) */
    for(int it=0; it<200000; it++){
        int s=0; int len=0; int steps = 1 + (int)(rnd()%18);
        for(int i=0;i<steps;i++){
            size_t n=d->aoff[s+1]-d->aoff[s]; if(!n) break;
            size_t pick=d->aoff[s]+(rnd()%n);
            const char*sy=d->sym[d->asym[pick]]; int L=strlen(sy);
            if(len+L>250) break;
            memcpy(w+len,sy,L); len+=L; s=d->atgt[pick];
        }
        w[len]=0; if(!len) continue;
        int a=dfa_accepts(d,w), b=kal_accepts(&k,w);
        tested++; accepted+=a;
        if(a!=b){ if(mismatch<5) printf("MISMATCH \"%s\": ref=%d kal=%d\n",w,a,b); mismatch++; }
    }
    /* 2. random junk strings */
    const char*alpha="aeioulnstgrkpqvfjm-.bcdhwxyz";
    for(int it=0; it<200000; it++){
        int len=1+(int)(rnd()%12);
        for(int i=0;i<len;i++) w[i]=alpha[rnd()%28];
        w[len]=0;
        int a=dfa_accepts(d,w), b=kal_accepts(&k,w);
        tested++; accepted+=a;
        if(a!=b){ if(mismatch<5) printf("MISMATCH \"%s\": ref=%d kal=%d\n",w,a,b); mismatch++; }
    }
    printf("tested %ld strings (%ld accepted by reference), mismatches: %ld\n",tested,accepted,mismatch);
    return mismatch?1:0;
}
