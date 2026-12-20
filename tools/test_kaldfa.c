#include "kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
int main(int argc,char**argv){
    int fd=open(argv[1],O_RDONLY); struct stat st; fstat(fd,&st);
    const uint8_t*buf=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
    Kal k; if(kal_open(&k,buf,st.st_size)){fprintf(stderr,"bad file\n");return 1;}
    fprintf(stderr,"kal.dfa: %u states, %u label-sets, %u symbols, %.2f MB\n",
            k.nstates,k.nsets,k.nsym,st.st_size/1048576.0);
    const char*good[]={"illu","Nuuk","illoqarfik","illoqarfimmi","oqarpoq","kalaallisut",
        "pissanganartumik","qimmit","nuannaarpoq","atuarfik","inuit","angut","aningaasat",
        "naalakkersuisut","oqaasileriffik","Nuummi","qujanaq","ullaakkut",NULL};
    const char*bad[]={"asdfgh","qqqqq","xyzzy","illoqarfikk","zzzz","Facebookimi",NULL};
    int ok=0,tot=0;
    for(int i=0;good[i];i++){int a=kal_accepts(&k,good[i]);tot++;ok+=a;
        printf("  %-20s %s\n",good[i],a?"OK":"*** REJECTED ***");}
    printf("  ---\n");
    for(int i=0;bad[i];i++) printf("  %-20s %s\n",bad[i],kal_accepts(&k,bad[i])?"*** ACCEPTED ***":"rejected");
    printf("accepted %d/%d valid words\n",ok,tot);
    return ok==tot?0:1;
}
