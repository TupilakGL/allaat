#include "dfa.h"
#include <assert.h>
static void vput(unsigned char**p,uint64_t v){while(v>=128){*(*p)++=(unsigned char)(v|0x80);v>>=7;}*(*p)++=(unsigned char)v;}
static uint64_t zz(int64_t d){return ((uint64_t)d<<1)^(uint64_t)(d>>63);}
static int cmp64(const void*a,const void*b){uint64_t x=*(const uint64_t*)a,y=*(const uint64_t*)b;return x<y?-1:x>y;}
int main(int argc,char**argv){
    Dfa*d=dfa_read(argv[1]); size_t N=d->nst;
    /* verify arcs sorted by symbol within each state */
    for(size_t s=0;s<N;s++) for(size_t k=d->aoff[s]+1;k<d->aoff[s+1];k++)
        if(d->asym[k]<=d->asym[k-1]){fprintf(stderr,"arcs not sorted at state %zu\n",s);exit(1);}
    /* BFS renumber */
    int *ord=malloc(N*4),*pos=malloc(N*4); for(size_t i=0;i<N;i++)pos[i]=-1;
    int *q=malloc(N*4); size_t qh=0,qt=0; q[qt++]=0;pos[0]=0;ord[0]=0; size_t c=1;
    while(qh<qt){int s=q[qh++];for(size_t k=d->aoff[s];k<d->aoff[s+1];k++){int t=d->atgt[k];
        if(pos[t]<0){pos[t]=c;ord[c]=t;c++;q[qt++]=t;}}}
    assert(c==N);
    /* label-set table */
    uint64_t *sig=malloc(N*8);
    for(size_t s=0;s<N;s++){uint64_t h=1469598103934665603ULL;
        for(size_t k=d->aoff[s];k<d->aoff[s+1];k++){h^=d->asym[k]+1;h*=1099511628211ULL;} sig[s]=h;}
    uint64_t *u=malloc(N*8); memcpy(u,sig,N*8); qsort(u,N,8,cmp64);
    size_t nset=0; for(size_t i=0;i<N;i++) if(i==0||u[i]!=u[i-1]) u[nset++]=u[i];
    fprintf(stderr,"label-sets: %zu\n",nset);
    if(nset>65535){fprintf(stderr,"too many label-sets\n");exit(1);}
    int *setof=malloc(N*4);
    for(size_t s=0;s<N;s++){ size_t lo=0,hi=nset;
        while(lo<hi){size_t m=(lo+hi)/2; if(u[m]<sig[s])lo=m+1; else hi=m;} setof[s]=(int)lo; }
    int *set_rep=malloc(nset*4); for(size_t i=0;i<nset;i++) set_rep[i]=-1;
    for(size_t s=0;s<N;s++) if(set_rep[setof[s]]<0) set_rep[setof[s]]=(int)s;

    /* encode state data in BFS order */
    size_t cap=64u<<20; unsigned char*data=malloc(cap); size_t dn=0;
    uint32_t *index=malloc(N*4);
    for(size_t i=0;i<N;i++){
        int s=ord[i];
        if(dn+8192>cap){cap*=2;data=realloc(data,cap);}
        index[i]=(uint32_t)dn;
        unsigned char*p=data+dn;
        int sid=setof[s]; *p++=(unsigned char)(sid&0xff); *p++=(unsigned char)(sid>>8);
        *p++=(unsigned char)(d->fin[s]?1:0);
        int dt[256],k=0; int idxs[256]; size_t n=d->aoff[s+1]-d->aoff[s];
        for(size_t j=d->aoff[s];j<d->aoff[s+1];j++){int t=pos[d->atgt[j]],f=-1;
            for(int m=0;m<k;m++) if(dt[m]==t){f=m;break;}
            if(f<0){f=k;dt[k++]=t;} idxs[j-d->aoff[s]]=f;}
        vput(&p,(uint64_t)k);
        for(int m=0;m<k;m++) vput(&p,zz((int64_t)dt[m]-(int64_t)i));
        int bits=0; while((1<<bits)<k) bits++;
        if(bits){ size_t nb=(n*bits+7)/8; memset(p,0,nb+8);
            for(size_t j=0;j<n;j++){ uint64_t bit=j*bits, by=bit>>3; int off=bit&7;
                uint64_t w; memcpy(&w,p+by,8); w |= ((uint64_t)idxs[j])<<off; memcpy(p+by,&w,8); }
            p+=nb; }
        dn = p-data;
    }
    fprintf(stderr,"state data: %.2f MB, index: %.2f MB\n", dn/1048576.0, N*4/1048576.0);

    /* Distance (in bytes) from each state to the nearest final state.
       Completion search is otherwise blind: fanout is ~27, so enumerating to
       depth 7 is exponential. With this, a branch that cannot reach a final
       state inside the remaining budget is pruned immediately. Saturates at 255. */
    unsigned char *dist = malloc(N);
    memset(dist, 0xFF, N);
    {
        /* reverse adjacency, weights = symbol byte length */
        size_t *rc = calloc(N+1, sizeof(size_t));
        for(size_t x=0;x<N;x++) for(size_t k=d->aoff[x];k<d->aoff[x+1];k++) rc[d->atgt[k]]++;
        size_t *rs = malloc((N+1)*sizeof(size_t)); size_t acc2=0;
        for(size_t x=0;x<N;x++){ rs[x]=acc2; acc2+=rc[x]; } rs[N]=acc2;
        int *rsrc = malloc(acc2*sizeof(int)); unsigned char *rw = malloc(acc2);
        size_t *rf2 = calloc(N,sizeof(size_t));
        for(size_t x=0;x<N;x++) for(size_t k=d->aoff[x];k<d->aoff[x+1];k++){
            int t=d->atgt[k]; size_t q2=rs[t]+rf2[t]++;
            rsrc[q2]=(int)x; rw[q2]=(unsigned char)strlen(d->sym[d->asym[k]]); }
        /* Dial buckets: weights are 1..4, so 256 buckets suffice */
        int *bucket_head = malloc(256*sizeof(int));
        int *next = malloc(N*sizeof(int));
        for(int i=0;i<256;i++) bucket_head[i]=-1;
        for(size_t x=0;x<N;x++) if(d->fin[x]){ dist[x]=0; next[x]=bucket_head[0]; bucket_head[0]=(int)x; }
        for(int dd=0; dd<255; dd++){
            int cur = bucket_head[dd & 255];
            while(cur >= 0){
                int nx = next[cur];
                if(dist[cur]==dd){
                    for(size_t k=rs[cur]; k<rs[cur+1]; k++){
                        int pr=rsrc[k]; int nd=dd+rw[k];
                        if(nd<255 && nd < dist[pr]){ dist[pr]=(unsigned char)nd;
                            next[pr]=bucket_head[nd & 255]; bucket_head[nd & 255]=pr; }
                    }
                }
                cur = nx;
            }
            bucket_head[dd & 255] = -1;
        }
        size_t unreach=0, maxd=0;
        for(size_t x=0;x<N;x++){ if(dist[x]==255) unreach++; else if(dist[x]>maxd) maxd=dist[x]; }
        fprintf(stderr,"dist-to-final: max %zu bytes, %zu states unreachable\n", maxd, unreach);
        free(rc);free(rs);free(rsrc);free(rw);free(rf2);free(bucket_head);free(next);
    }
    /* write file */
    FILE*f=fopen(argv[2],"wb");
    size_t off_sym=56;  /* 8 magic + 16 u32 + 32 u64 */
    size_t symbytes=0; for(uint32_t i=0;i<(uint32_t)d->nsym;i++) symbytes+=1+strlen(d->sym[i]);
    size_t off_sets=off_sym+symbytes;
    size_t setbytes=0; for(size_t i=0;i<nset;i++){int s=set_rep[i]; setbytes+=1+(d->aoff[s+1]-d->aoff[s]);}
    size_t off_dist=off_sets+setbytes;
    size_t off_index=off_dist+N; off_index=(off_index+3)&~3ull;
    size_t off_data=off_index+N*4;
    fwrite("KALDFA02",8,1,f);
    uint32_t hh[4]={(uint32_t)N,(uint32_t)nset,(uint32_t)d->nsym,0}; fwrite(hh,4,4,f);
    uint64_t oo[4]={off_sym,off_sets,off_index,off_data}; fwrite(oo,8,4,f);
    /* note: off_dist is implicit — it directly follows the label-set table */
    for(uint32_t i=0;i<(uint32_t)d->nsym;i++){unsigned char L=strlen(d->sym[i]);fwrite(&L,1,1,f);fwrite(d->sym[i],L,1,f);}
    for(size_t i=0;i<nset;i++){int s=set_rep[i]; unsigned char nn=(unsigned char)(d->aoff[s+1]-d->aoff[s]);
        fwrite(&nn,1,1,f); for(size_t k=d->aoff[s];k<d->aoff[s+1];k++) fwrite(&d->asym[k],1,1,f);}
    /* states are stored in BFS order, so the distances must be too */
    for(size_t i=0;i<N;i++) fputc(dist[ord[i]], f);
    while((size_t)ftell(f)<off_index) fputc(0,f);
    fwrite(index,4,N,f);
    fwrite(data,1,dn,f);
    for(int i=0;i<16;i++) fputc(0,f);   /* padding: kal_idx reads 8 bytes at a time */
    long total=ftell(f); fclose(f);
    fprintf(stderr,"TOTAL %s = %.2f MB\n",argv[2],total/1048576.0);
    return 0;
}
