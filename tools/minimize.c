/* Moore partition-refinement minimization of the determinized surface DFA. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>

static size_t nst; static long long narc; static int nsym;
static char symname[256][8];
static size_t *aoff; static unsigned char *asym; static int *atgt; static unsigned char *fin;

static void die(const char*m){fprintf(stderr,"%s\n",m);exit(1);}

int main(int argc,char**argv){
    FILE*f=fopen(argv[1],"rb"); if(!f) die("open");
    if(fread(&nst,8,1,f)!=1) die("hdr"); fread(&narc,8,1,f); fread(&nsym,4,1,f);
    for(int i=0;i<nsym;i++){unsigned char L; fread(&L,1,1,f); fread(symname[i],L,1,f); symname[i][L]=0;}
    fprintf(stderr,"in: %zu states, %lld arcs, %d symbols\n",nst,narc,nsym);
    aoff=malloc((nst+1)*sizeof(size_t)); asym=malloc(narc); atgt=malloc((size_t)narc*4); fin=malloc(nst);
    size_t p=0;
    for(size_t s=0;s<nst;s++){
        int len; fread(&len,4,1,f); fread(&fin[s],1,1,f);
        aoff[s]=p;
        for(int k=0;k<len;k++){int sy,tg; fread(&sy,4,1,f); fread(&tg,4,1,f); asym[p]=(unsigned char)sy; atgt[p]=tg; p++;}
    }
    aoff[nst]=p; fclose(f);
    fprintf(stderr,"read %zu arcs\n",p);

    int *blk=malloc(nst*4), *nb=malloc(nst*4);
    for(size_t s=0;s<nst;s++) blk[s]=fin[s]?1:0;
    size_t nblocks=2;
    /* hash table for signatures */
    size_t hc=1; while(hc < nst*2) hc<<=1; size_t hm=hc-1;
    uint64_t *hk=malloc(hc*8); int *hv=malloc(hc*4);
    clock_t t0=clock();
    for(int iter=1;iter<200;iter++){
        memset(hk,0,hc*8);
        size_t nn=0;
        for(size_t s=0;s<nst;s++){
            uint64_t h=1469598103934665603ULL;
            h^=(uint32_t)blk[s]+1; h*=1099511628211ULL;
            for(size_t k=aoff[s];k<aoff[s+1];k++){
                h^=(uint32_t)asym[k]+0x9e37; h*=1099511628211ULL;
                h^=(uint32_t)blk[atgt[k]]+1; h*=1099511628211ULL;
            }
            h|=1;
            size_t i=h&hm;
            while(hk[i]){ if(hk[i]==h) break; i=(i+1)&hm; }
            if(!hk[i]){ hk[i]=h; hv[i]=nn++; }
            nb[s]=hv[i];
        }
        memcpy(blk,nb,nst*4);
        fprintf(stderr,"  iter %2d: %zu blocks (%.0fs)\n",iter,nn,(double)(clock()-t0)/CLOCKS_PER_SEC);
        if(nn==nblocks) break;
        nblocks=nn;
    }
    fprintf(stderr,"MINIMIZED: %zu states (from %zu)\n",nblocks,nst);

    /* build minimized machine: representative = first state seen per block */
    int *rep=malloc(nblocks*4); for(size_t i=0;i<nblocks;i++) rep[i]=-1;
    for(size_t s=0;s<nst;s++) if(rep[blk[s]]<0) rep[blk[s]]=(int)s;
    long long marc=0; for(size_t b=0;b<nblocks;b++){int s=rep[b]; marc+=aoff[s+1]-aoff[s];}
    fprintf(stderr,"minimized arcs: %lld  (%.1f per state)\n",marc,(double)marc/nblocks);
    /* renumber so start block = 0 */
    int startb=blk[0];
    int *ren=malloc(nblocks*4); ren[startb]=0; int c=1;
    for(size_t b=0;b<nblocks;b++) if((int)b!=startb) ren[b]=c++;
    FILE*o=fopen(argv[2],"wb");
    fwrite(&nblocks,8,1,o); fwrite(&marc,8,1,o); fwrite(&nsym,4,1,o);
    for(int i=0;i<nsym;i++){unsigned char L=strlen(symname[i]); fwrite(&L,1,1,o); fwrite(symname[i],L,1,o);}
    int *inv=malloc(nblocks*4);
    for(size_t x=0;x<nblocks;x++) inv[ren[x]]=(int)x;
    for(size_t bb=0;bb<nblocks;bb++){
        size_t b=(size_t)inv[bb];
        int s=rep[b]; int len=(int)(aoff[s+1]-aoff[s]);
        fwrite(&len,4,1,o); fwrite(&fin[s],1,1,o);
        for(size_t k=aoff[s];k<aoff[s+1];k++){int sy=asym[k]; int tg=ren[blk[atgt[k]]]; fwrite(&sy,4,1,o); fwrite(&tg,4,1,o);}
    }
    fclose(o);
    fprintf(stderr,"wrote %s\n",argv[2]);
    return 0;
}
