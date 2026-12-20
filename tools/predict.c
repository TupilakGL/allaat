/* Greenlandic prediction: corpus frequency first, morphology for the tail,
   bigrams for the next word. All three data files are mmap'd read-only —
   this is the reference implementation for the iOS keyboard extension.
     usage: predict kal.dfa kal.frq kal.bg <prefix|+word> ...
   A leading '+' asks for next-word predictions after that word. */
#include "kalpredict.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdio.h>
#include <time.h>

static const uint8_t* map(const char*p,size_t*sz){
    int fd=open(p,O_RDONLY); if(fd<0){perror(p);exit(1);}
    struct stat st; fstat(fd,&st); *sz=st.st_size;
    const uint8_t*b=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
    if(b==MAP_FAILED){perror("mmap");exit(1);} close(fd); return b;
}
int main(int argc,char**argv){
    if(getenv("KAL_W")) kal_rank_w=atoi(getenv("KAL_W"));
    if(getenv("KAL_L")) kal_rank_l=atoi(getenv("KAL_L"));
    if(getenv("KAL_P")) kal_rank_p=atoi(getenv("KAL_P"));
    if(argc<4){fprintf(stderr,"usage: predict kal.dfa kal.frq kal.bg [words...]\n");return 2;}
    size_t s1,s2,s3;
    const uint8_t*b1=map(argv[1],&s1),*b2=map(argv[2],&s2),*b3=map(argv[3],&s3);
    Kal k; Freq f; Bg bg;
    if(kal_open(&k,b1,s1)){fprintf(stderr,"bad dfa\n");return 1;}
    if(freq_open(&f,b2,s2)){fprintf(stderr,"bad freq\n");return 1;}
    if(bg_open(&bg,b3,s3)){fprintf(stderr,"bad bigrams\n");return 1;}
    fprintf(stderr,"%u states (%.1f MB) + %u words (%.1f MB) + %u bigrams (%.0f KB)\n\n",
            k.nstates,s1/1048576.0,f.n,s2/1048576.0,bg.npairs,s3/1024.0);
    Cand out[16];
    for(int i=4;i<argc;i++){
        const char*q=argv[i];
        int n = (q[0]=='+') ? kal_next(&f,&bg,q+1,out,8)
                            : kal_predict(&k,&f,q,out,8);
        printf("=== \"%s\"\n",q);
        for(int j=0;j<n;j++)
            printf("   %-32s %s\n",out[j].w,out[j].morph?"· morphology":"");
        if(!n) printf("   (no completion)\n");
        printf("\n");
    }
    const char*b[]={"illoqarfi","Illoqarfi","atuar","Nuannaar","qimmi","Kalaal","inu","naalak"};
    clock_t t0=clock(); for(int r=0;r<500;r++) for(int i=0;i<8;i++) kal_predict(&k,&f,b[i],out,8);
    fprintf(stderr,"%.3f ms per prediction\n",1000.0*(clock()-t0)/CLOCKS_PER_SEC/4000);
    return 0;
}
