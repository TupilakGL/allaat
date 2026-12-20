/* corpus/kal.bigram (text) -> kal.bg, with word ids resolved against kal.frq. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include "kalfreq.h"

static Freq F;
static int word_id(const char *w){
    int len=(int)strlen(w);
    uint32_t i=freq_lower(&F,w,len);
    if (i<F.n && freq_len(&F,i)==len && !memcmp(freq_word(&F,i),w,len)) return (int)i;
    return -1;
}
typedef struct { uint32_t l,r,c; } P;
static int cmp(const void*a,const void*b){
    const P*x=a,*y=b;
    if (x->l!=y->l) return x->l<y->l?-1:1;
    if (x->c!=y->c) return x->c>y->c?-1:1;          /* count desc */
    int ll=freq_len(&F,x->r), lr=freq_len(&F,y->r);
    int n=ll<lr?ll:lr;
    int d=memcmp(freq_word(&F,x->r),freq_word(&F,y->r),n);
    if (d) return d;
    return ll<lr?-1:1;
}
int main(int argc,char**argv){
    if(argc<4){fprintf(stderr,"usage: build_bigrambin kal.bigram kal.frq kal.bg\n");return 1;}
    int fd=open(argv[2],O_RDONLY); struct stat st; fstat(fd,&st);
    const uint8_t*fb=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
    if(freq_open(&F,fb,st.st_size)){fprintf(stderr,"bad kal.frq\n");return 1;}
    FILE*f=fopen(argv[1],"rb"); if(!f){perror(argv[1]);return 1;}
    size_t cap=1<<16,n=0; P*p=malloc(cap*sizeof(P)); char line[512];
    long dropped=0;
    while(fgets(line,sizeof line,f)){
        char*t1=strchr(line,'\t'); if(!t1)continue; *t1=0;
        char*t2=strchr(t1+1,'\t'); if(!t2)continue; *t2=0;
        int l=word_id(line), r=word_id(t1+1);
        if(l<0||r<0){dropped++;continue;}
        if(n>=cap){cap*=2;p=realloc(p,cap*sizeof(P));}
        p[n].l=(uint32_t)l; p[n].r=(uint32_t)r; p[n].c=(uint32_t)atol(t2+1); n++;
    }
    fclose(f);
    qsort(p,n,sizeof(P),cmp);
    uint32_t nleft=0;
    for(size_t i=0;i<n;i++) if(i==0||p[i].l!=p[i-1].l) nleft++;
    FILE*o=fopen(argv[3],"wb");
    fwrite("KALBG001",8,1,o);
    uint32_t h[4]={nleft,(uint32_t)n,0,0}; fwrite(h,4,4,o);
    for(size_t i=0;i<n;i++) if(i==0||p[i].l!=p[i-1].l) fwrite(&p[i].l,4,1,o);
    uint32_t offv=0;
    for(size_t i=0;i<n;i++) if(i==0||p[i].l!=p[i-1].l){ offv=(uint32_t)i; fwrite(&offv,4,1,o); }
    offv=(uint32_t)n; fwrite(&offv,4,1,o);
    for(size_t i=0;i<n;i++){ fwrite(&p[i].r,4,1,o); fwrite(&p[i].c,4,1,o); }
    long total=ftell(o); fclose(o);
    fprintf(stderr,"%u left words, %zu pairs (%ld dropped: word not in kal.frq), %.1f KB -> %s\n",
            nleft,n,dropped,total/1024.0,argv[3]);
    return 0;
}
