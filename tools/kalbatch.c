/* Batch driver for differential testing against the Swift port.
   stdin lines:  prefix          -> completion query
                 +word           -> next-word query
   output:       query<TAB>word:morph|word:morph|...  */
#include "kalpredict.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdio.h>

static const uint8_t* map(const char*p,size_t*sz){
    int fd=open(p,O_RDONLY); if(fd<0){perror(p);exit(1);}
    struct stat st; fstat(fd,&st); *sz=st.st_size;
    const uint8_t*b=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
    close(fd); return b;
}
int main(int argc,char**argv){
    if(argc<4){fprintf(stderr,"usage: kalbatch kal.dfa kal.frq kal.bg < queries\n");return 2;}
    size_t s1,s2,s3;
    const uint8_t*b1=map(argv[1],&s1),*b2=map(argv[2],&s2),*b3=map(argv[3],&s3);
    Kal k; Freq f; Bg bg;
    if(kal_open(&k,b1,s1)){fprintf(stderr,"bad dfa\n");return 1;}
    if(freq_open(&f,b2,s2)){fprintf(stderr,"bad freq\n");return 1;}
    if(bg_open(&bg,b3,s3)){fprintf(stderr,"bad bigrams\n");return 1;}
    char line[512]; Cand out[16];
    while(fgets(line,sizeof line,stdin)){
        size_t L=strlen(line); while(L&&(line[L-1]=='\n'||line[L-1]=='\r')) line[--L]=0;
        if(!L) continue;
        int n = (line[0]=='+') ? kal_next(&f,&bg,line+1,out,8)
                               : kal_predict(&k,&f,line,out,8);
        printf("%s\t",line);
        for(int j=0;j<n;j++) printf("%s%s:%d",j?"|":"",out[j].w,out[j].morph);
        printf("\n");
    }
    return 0;
}
