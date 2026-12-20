/* Weight pushing + Moore minimization of the weighted surface DFA (wdet.c).
 *
 * Pushing: d(q) = cheapest cost from q to acceptance; every arc becomes
 * w + d(dst) - d(src) and every final weight fw - d(q). Afterwards each state
 * has a zero-cost path to acceptance, so the cost of a completion is simply
 * the sum of weights *after* the prefix — the search needs no lookahead —
 * and states that differ only in where cost sat become mergeable.
 *
 *   usage: wmin in.wraw out.wmin
 * out has the wraw layout: u64 nstates, u64 narcs, u32 nsym, symbols,
 *   per state: u32 narcs, u8 final, u8 finalWeight, narcs * (u32 sym, u32 w, u32 target)
 * and a u32 d(start) trailer (the constant dropped by pushing).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>

static void die(const char*m){fprintf(stderr,"%s\n",m);exit(1);}
#define INF 0x3fffffff

/* binary heap of (dist, state) */
static uint64_t *heap; static size_t hn;
static void push(uint64_t v){ size_t i=hn++; heap[i]=v; while(i){ size_t p=(i-1)/2; if(heap[p]<=heap[i]) break; uint64_t t=heap[p]; heap[p]=heap[i]; heap[i]=t; i=p; } }
static uint64_t pop(void){ uint64_t r=heap[0]; heap[0]=heap[--hn]; size_t i=0;
    for(;;){ size_t l=2*i+1, m=i; if(l<hn&&heap[l]<heap[m]) m=l; if(l+1<hn&&heap[l+1]<heap[m]) m=l+1; if(m==i) break; uint64_t t=heap[m]; heap[m]=heap[i]; heap[i]=t; i=m; }
    return r; }

int main(int argc,char**argv){
    if(argc<3) die("usage: wmin in.wraw out.wmin");
    FILE*f=fopen(argv[1],"rb"); if(!f) die("open");
    size_t nst; long long narc; int nsym; static char symname[256][16];
    if(fread(&nst,8,1,f)!=1) die("hdr"); fread(&narc,8,1,f); fread(&nsym,4,1,f);
    for(int i=0;i<nsym;i++){unsigned char L; fread(&L,1,1,f); fread(symname[i],L,1,f); symname[i][L]=0;}
    fprintf(stderr,"in: %zu states, %lld arcs, %d symbols\n",nst,narc,nsym);
    size_t *aoff=malloc((nst+1)*sizeof(size_t)); unsigned char *asym=malloc(narc);
    int *atgt=malloc((size_t)narc*4); int *aw=malloc((size_t)narc*4);
    unsigned char *fin=malloc(nst); int *fw=malloc(nst*4);
    size_t p=0; uint32_t buf[3*512];
    for(size_t s=0;s<nst;s++){
        int len; unsigned char fb, wb; fread(&len,4,1,f); fread(&fb,1,1,f); fread(&wb,1,1,f);
        fin[s]=fb; fw[s]=wb; aoff[s]=p;
        if(len>512) die("state too wide");
        fread(buf,4,(size_t)len*3,f);
        for(int k=0;k<len;k++){ asym[p]=(unsigned char)buf[3*k]; aw[p]=(int)buf[3*k+1]; atgt[p]=(int)buf[3*k+2]; p++; }
    }
    aoff[nst]=p; fclose(f);

    /* ---- d(q) by Dijkstra on the reversed graph ---- */
    clock_t t0=clock();
    size_t *roff=calloc(nst+1,sizeof(size_t));
    for(size_t k=0;k<p;k++) roff[atgt[k]+1]++;
    for(size_t s=0;s<nst;s++) roff[s+1]+=roff[s];
    int *rsrc=malloc(p*4); int *rw=malloc(p*4); size_t *fill=malloc(nst*sizeof(size_t));
    memcpy(fill,roff,nst*sizeof(size_t));
    for(size_t s=0;s<nst;s++) for(size_t k=aoff[s];k<aoff[s+1];k++){ size_t q=fill[atgt[k]]++; rsrc[q]=(int)s; rw[q]=aw[k]; }
    free(fill);
    int *d=malloc(nst*4); for(size_t s=0;s<nst;s++) d[s]=INF;
    heap=malloc((p+nst+1)*8); hn=0;
    for(size_t s=0;s<nst;s++) if(fin[s]){ d[s]=fw[s]; push(((uint64_t)fw[s]<<32)|s); }
    while(hn){ uint64_t v=pop(); int dv=(int)(v>>32); size_t s=(uint32_t)v; if(dv!=d[s]) continue;
        for(size_t k=roff[s];k<roff[s+1];k++){ int u=rsrc[k]; int nd=dv+rw[k]; if(nd<d[u]){ d[u]=nd; push(((uint64_t)nd<<32)|(uint32_t)u); } } }
    free(heap); free(rsrc); free(rw); free(roff);
    size_t dead=0; int dmax=0; for(size_t s=0;s<nst;s++){ if(d[s]==INF) dead++; else if(d[s]>dmax) dmax=d[s]; }
    fprintf(stderr,"shortest distance: d(start)=%d, max %d, %zu dead states (%.0fs)\n",d[0],dmax,dead,(double)(clock()-t0)/CLOCKS_PER_SEC);
    if(d[0]==INF) die("start is dead");

    /* ---- push ---- */
    long hist[64]={0}; long fhist[64]={0}; long dropped=0;
    for(size_t s=0;s<nst;s++){
        if(d[s]==INF) continue;
        for(size_t k=aoff[s];k<aoff[s+1];k++){
            if(d[atgt[k]]==INF){ asym[k]=255; dropped++; continue; }   /* arc into a dead state */
            aw[k]=aw[k]+d[atgt[k]]-d[s];
            if(aw[k]<0) die("negative pushed weight");
            hist[aw[k]<63?aw[k]:63]++;
        }
        if(fin[s]){ fw[s]-=d[s]; fhist[fw[s]<63?fw[s]:63]++; }
    }
    fprintf(stderr,"dropped %ld arcs into dead states\npushed arc weights:",dropped);
    for(int i=0;i<64;i++) if(hist[i]) fprintf(stderr," %d:%ld",i,hist[i]);
    fprintf(stderr,"\npushed final weights:");
    for(int i=0;i<64;i++) if(fhist[i]) fprintf(stderr," %d:%ld",i,fhist[i]);
    fprintf(stderr,"\n");

    /* ---- Moore refinement; dead states form their own block and are never emitted ---- */
    int *blk=malloc(nst*4), *nb=malloc(nst*4);
    size_t hc=1; while(hc<nst*2) hc<<=1; size_t hm=hc-1;
    uint64_t *hk=malloc(hc*8); int *hv=malloc(hc*4);
    /* initial partition: (dead, final, final weight) */
    memset(hk,0,hc*8); size_t nblocks=0;
    for(size_t s=0;s<nst;s++){
        uint64_t h = d[s]==INF ? 7 : ((uint64_t)(fin[s]?1:0)<<8 | (uint64_t)fw[s]) + 9;
        size_t i=(h*0x9e3779b97f4a7c15ULL)&hm; while(hk[i]&&hk[i]!=h) i=(i+1)&hm;
        if(!hk[i]){ hk[i]=h; hv[i]=(int)nblocks++; } blk[s]=hv[i];
    }
    for(int iter=1;iter<400;iter++){
        memset(hk,0,hc*8); size_t nn=0;
        for(size_t s=0;s<nst;s++){
            uint64_t h=1469598103934665603ULL;
            h^=(uint32_t)blk[s]+1; h*=1099511628211ULL;
            if(d[s]!=INF) for(size_t k=aoff[s];k<aoff[s+1];k++){
                if(asym[k]==255) continue;
                h^=(uint32_t)asym[k]+0x9e37; h*=1099511628211ULL;
                h^=(uint32_t)aw[k]+0x51ed; h*=1099511628211ULL;
                h^=(uint32_t)blk[atgt[k]]+1; h*=1099511628211ULL;
            }
            h|=1;
            size_t i=h&hm; while(hk[i]&&hk[i]!=h) i=(i+1)&hm;
            if(!hk[i]){ hk[i]=h; hv[i]=(int)nn++; }
            nb[s]=hv[i];
        }
        memcpy(blk,nb,nst*4);
        fprintf(stderr,"  iter %2d: %zu blocks (%.0fs)\n",iter,nn,(double)(clock()-t0)/CLOCKS_PER_SEC);
        if(nn==nblocks) break;
        nblocks=nn;
    }

    /* representatives; drop the dead block; start becomes 0 */
    int *rep=malloc(nblocks*4); for(size_t i=0;i<nblocks;i++) rep[i]=-1;
    for(size_t s=0;s<nst;s++) if(rep[blk[s]]<0) rep[blk[s]]=(int)s;
    int *ren=malloc(nblocks*4); for(size_t i=0;i<nblocks;i++) ren[i]=-1;
    int c=0; ren[blk[0]]=c++;
    for(size_t b=0;b<nblocks;b++) if(ren[b]<0 && d[rep[b]]!=INF) ren[b]=c++;
    size_t live=c; long long marc=0;
    int *inv=malloc(live*4);
    for(size_t b=0;b<nblocks;b++) if(ren[b]>=0){ inv[ren[b]]=(int)b; int s=rep[b];
        for(size_t k=aoff[s];k<aoff[s+1];k++) if(asym[k]!=255) marc++; }
    fprintf(stderr,"MINIMIZED: %zu states, %lld arcs (from %zu / %lld)\n",live,marc,nst,narc);

    FILE*o=fopen(argv[2],"wb");
    uint64_t L64=live; fwrite(&L64,8,1,o); fwrite(&marc,8,1,o); fwrite(&nsym,4,1,o);
    for(int i=0;i<nsym;i++){unsigned char L=strlen(symname[i]); fwrite(&L,1,1,o); fwrite(symname[i],L,1,o);}
    for(size_t x=0;x<live;x++){
        int s=rep[inv[x]]; int len=0;
        for(size_t k=aoff[s];k<aoff[s+1];k++) if(asym[k]!=255) len++;
        unsigned char fb=fin[s], wb=(unsigned char)(fin[s]?fw[s]:0);
        fwrite(&len,4,1,o); fwrite(&fb,1,1,o); fwrite(&wb,1,1,o);
        for(size_t k=aoff[s];k<aoff[s+1];k++){ if(asym[k]==255) continue;
            uint32_t t[3]={asym[k],(uint32_t)aw[k],(uint32_t)ren[blk[atgt[k]]]}; fwrite(t,4,3,o); }
    }
    uint32_t d0=d[0]; fwrite(&d0,4,1,o);
    fclose(o);
    fprintf(stderr,"wrote %s\n",argv[2]);
    return 0;
}
