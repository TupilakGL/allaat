/* Morphology-only completions straight from the automaton (no corpus ranking).
   Useful for inspecting what the FST alone can produce.
     usage: complete_api kal.dfa <prefix> ...  */
#include "kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <time.h>

static KalQN qbuf[200000];
static char out[16][96];

int main(int argc,char**argv){
    int fd=open(argv[1],O_RDONLY); struct stat st; fstat(fd,&st);
    const uint8_t*buf=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
    Kal k; if(kal_open(&k,buf,st.st_size)){fprintf(stderr,"bad dfa\n");return 1;}
    for(int i=2;i<argc;i++){
        int n=kal_complete(&k,argv[i],out,10,7,qbuf,200000);
        printf("\n=== \"%s\" ===\n",argv[i]);
        if(n<0){ printf("  (not a valid Greenlandic prefix)\n"); continue; }
        if(n==0){ printf("  (no completion within budget)\n"); continue; }
        for(int j=0;j<n;j++) printf("  %s\n",out[j]);
    }
    const char*b[]={"illoqarfi","oqarp","atuar","nuannaar","qimmi","kalaal","inu","naalakkersui"};
    clock_t t0=clock(); int reps=500;
    for(int r=0;r<reps;r++) for(int i=0;i<8;i++) kal_complete(&k,b[i],out,10,7,qbuf,200000);
    printf("\n--- %.3f ms per completion query ---\n",1000.0*(clock()-t0)/CLOCKS_PER_SEC/(reps*8));
    return 0;
}
