/* How compressible is the weighted DFA? Counts distinct label-sets, weight
   vectors and (labels, weights, final) shapes, and distinct targets per state. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
static int cmp64(const void*a,const void*b){uint64_t x=*(const uint64_t*)a,y=*(const uint64_t*)b;return x<y?-1:x>y;}
static size_t distinct(uint64_t *v, size_t n){ qsort(v,n,8,cmp64); size_t d=0; for(size_t i=0;i<n;i++) if(!i||v[i]!=v[i-1]) d++; return d; }
int main(int argc,char**argv){
    FILE*f=fopen(argv[1],"rb"); size_t nst; long long na; int nsym; fread(&nst,8,1,f); fread(&na,8,1,f); fread(&nsym,4,1,f);
    for(int i=0;i<nsym;i++){unsigned char L; char b[32]; fread(&L,1,1,f); fread(b,L,1,f);}
    uint64_t *ls=malloc(nst*8),*wv=malloc(nst*8),*sh=malloc(nst*8); long tg=0; long wbits[3]={0};
    uint32_t t[3*256]; int maxw=0;
    for(size_t s=0;s<nst;s++){ int len; unsigned char fb,wb; fread(&len,4,1,f); fread(&fb,1,1,f); fread(&wb,1,1,f); fread(t,4,(size_t)len*3,f);
        uint64_t h1=1469598103934665603ULL,h2=h1; int tl[256],k=0;
        for(int j=0;j<len;j++){ h1^=t[3*j]+1; h1*=1099511628211ULL; h2^=t[3*j+1]+7; h2*=1099511628211ULL; if((int)t[3*j+1]>maxw) maxw=t[3*j+1];
            int x=t[3*j+2],fnd=0; for(int m=0;m<k;m++) if(tl[m]==x){fnd=1;break;} if(!fnd) tl[k++]=x; }
        h2^=(fb*16+wb)*0x9e37; h2*=1099511628211ULL;
        ls[s]=h1; wv[s]=h2; sh[s]=h1*31+h2; tg+=k; }
    printf("states %zu arcs %lld, distinct targets %ld (%.2f/arc), max arc weight %d\n",nst,na,tg,(double)tg/na,maxw);
    printf("label-sets %zu, weight vectors %zu, shapes %zu\n",distinct(ls,nst),distinct(wv,nst),distinct(sh,nst));
    return 0;
}
