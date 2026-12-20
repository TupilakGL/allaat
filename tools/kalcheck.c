/* Read words (one per line) on stdin, print "word<TAB>1|0" — 1 if the
   Kalaallisut surface automaton accepts it. Used to separate Greenlandic
   from Danish/English in bilingual corpora. */
#include "kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
int main(int argc,char**argv){
    if(argc<2){fprintf(stderr,"usage: kalcheck kal.dfa < words\n");return 1;}
    int fd=open(argv[1],O_RDONLY); struct stat st; fstat(fd,&st);
    const uint8_t*buf=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
    Kal k; if(kal_open(&k,buf,st.st_size)){fprintf(stderr,"bad dfa\n");return 1;}
    char line[512];
    while(fgets(line,sizeof line,stdin)){
        size_t L=strlen(line); while(L&&(line[L-1]=='\n'||line[L-1]=='\r')) line[--L]=0;
        if(!L) continue;
        printf("%s\t%d\n",line,kal_accepts(&k,line));
    }
    return 0;
}
