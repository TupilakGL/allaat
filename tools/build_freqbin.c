/* kal.freq (text)  ->  kal.frq (compact, mmap-able). Keeps the top N by count. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
typedef struct { char*w; uint32_t c; } E;
static int bycount(const void*a,const void*b){
    const E*x=a,*y=b; if(x->c!=y->c) return x->c<y->c?1:-1; return strcmp(x->w,y->w); }
static int byword(const void*a,const void*b){ return strcmp(((const E*)a)->w,((const E*)b)->w); }
int main(int argc,char**argv){
    if(argc<3){fprintf(stderr,"usage: build_freqbin kal.freq kal.frq [topN]\n");return 1;}
    long topN = argc>3 ? atol(argv[3]) : 0;
    FILE*f=fopen(argv[1],"rb"); if(!f){perror(argv[1]);return 1;}
    size_t cap=1<<16,n=0; E*e=malloc(cap*sizeof(E)); char line[512];
    while(fgets(line,sizeof line,f)){
        char*t=strchr(line,'\t'); if(!t)continue; *t=0;
        size_t L=strlen(t+1); char*v=t+1; while(L&&(v[L-1]=='\n'||v[L-1]=='\r')) v[--L]=0;
        if(n>=cap){cap*=2;e=realloc(e,cap*sizeof(E));}
        e[n].w=strdup(line); e[n].c=(uint32_t)atol(v); n++;
    }
    fclose(f);
    qsort(e,n,sizeof(E),bycount);
    if(topN>0 && (size_t)topN<n) n=topN;
    qsort(e,n,sizeof(E),byword);
    uint32_t bloblen=0; for(size_t i=0;i<n;i++) bloblen+=strlen(e[i].w);
    FILE*o=fopen(argv[2],"wb");
    fwrite("KALFRQ01",8,1,o);
    uint32_t h[4]={(uint32_t)n,bloblen,0,0}; fwrite(h,4,4,o);
    uint32_t acc=0;
    for(size_t i=0;i<n;i++){ fwrite(&acc,4,1,o); acc+=strlen(e[i].w); }
    fwrite(&acc,4,1,o);
    for(size_t i=0;i<n;i++) fwrite(&e[i].c,4,1,o);
    for(size_t i=0;i<n;i++) fwrite(e[i].w,1,strlen(e[i].w),o);
    long total=ftell(o); fclose(o);
    fprintf(stderr,"%zu words, blob %u B, total %.2f MB -> %s\n",n,bloblen,total/1048576.0,argv[2]);
    return 0;
}
