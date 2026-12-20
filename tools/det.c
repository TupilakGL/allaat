/* Determinize the trimmed lower-side projection of kal.foma. */
#include "fomanet.h"
#include <stdint.h>
#include <time.h>

static Net *n; static int N;
static int *es,*et;            /* eps adjacency */
static int *ls; static int *lt; static unsigned char *lsym;  /* labelled adjacency, dense symbol ids */
static unsigned char *mark; static int *stk;
static int nsym; static char *symname[256]; static int dense_of[8192];

/* ---- subset arena ---- */
static int *arena; static size_t arena_n, arena_cap;
/* ---- hash: subset-hash -> dfa state ---- */
static uint64_t *hkey; static int *hval; static size_t hcap, hmask;
/* ---- dfa states ---- */
static size_t *dfa_off; static int *dfa_len; static size_t dfa_n, dfa_cap;
static unsigned char *dfa_final;

static uint64_t hash_of(const int*s,int c){
    uint64_t h=1469598103934665603ULL;
    for(int i=0;i<c;i++){h^=(uint32_t)s[i];h*=1099511628211ULL;}
    return (h^((uint64_t)c<<40))|1;
}
static int cmpi(const void*a,const void*b){int x=*(const int*)a,y=*(const int*)b;return x<y?-1:x>y;}

static int intern(int *set,int cnt,int *isnew){
    qsort(set,cnt,4,cmpi);
    uint64_t h=hash_of(set,cnt);
    size_t i=h&hmask;
    while(hkey[i]){
        if(hkey[i]==h){ int d=hval[i];
            if(dfa_len[d]==cnt && !memcmp(arena+dfa_off[d],set,(size_t)cnt*4)){ *isnew=0; return d; } }
        i=(i+1)&hmask;
    }
    if(arena_n+cnt>arena_cap){ arena_cap*=2; arena=realloc(arena,arena_cap*4); if(!arena){fprintf(stderr,"arena OOM\n");exit(2);} }
    if(dfa_n>=dfa_cap){ dfa_cap*=2; dfa_off=realloc(dfa_off,dfa_cap*sizeof(size_t)); dfa_len=realloc(dfa_len,dfa_cap*4); dfa_final=realloc(dfa_final,dfa_cap); }
    int d=dfa_n++;
    dfa_off[d]=arena_n; dfa_len[d]=cnt;
    memcpy(arena+arena_n,set,(size_t)cnt*4); arena_n+=cnt;
    int fin=0; for(int k=0;k<cnt;k++) if(n->final[set[k]]){fin=1;break;}
    dfa_final[d]=fin;
    hkey[i]=h; hval[i]=d;
    *isnew=1; return d;
}
static void closure(int*set,int*cnt){
    int sp=0; for(int i=0;i<*cnt;i++){int s=set[i]; if(!mark[s]){mark[s]=1;stk[sp++]=s;}}
    int out=0;
    while(sp){int s=stk[--sp]; set[out++]=s;
        for(int k=es[s];k<es[s+1];k++){int t=et[k]; if(!mark[t]){mark[t]=1;stk[sp++]=t;}}}
    *cnt=out;
}
static void unmark(int*s,int c){for(int i=0;i<c;i++)mark[s[i]]=0;}

int main(int argc,char**argv){
    n=net_read(argv[1]); N=n->nstates;
    int at=-1; for(int i=0;i<n->nsigma;i++) if(n->sigma[i]&&!strcmp(n->sigma[i],"@")) at=i;
    /* dense symbol ids for lower labels actually used */
    memset(dense_of,-1,sizeof dense_of); nsym=0;
    for(int s=0;s<N;s++)for(int i=n->arc_start[s];i<n->arc_start[s+1];i++){
        int o=n->arcs[i].out; if(o==0||o==at) continue;
        if(dense_of[o]<0){ dense_of[o]=nsym; symname[nsym]=n->sigma[o]; nsym++; if(nsym>255){fprintf(stderr,"too many symbols\n");exit(1);} } }
    fprintf(stderr,"dense lower symbols: %d\n", nsym);
    int *ec=calloc(N+1,4),*lc=calloc(N+1,4);
    for(int s=0;s<N;s++)for(int i=n->arc_start[s];i<n->arc_start[s+1];i++){
        int o=n->arcs[i].out; if(o==at) continue; (o==0?ec:lc)[s]++; }
    es=malloc((N+1)*4); ls=malloc((N+1)*4);
    long a=0,b=0; for(int s=0;s<N;s++){es[s]=a;a+=ec[s];ls[s]=b;b+=lc[s];} es[N]=a; ls[N]=b;
    et=malloc((size_t)a*4); lt=malloc((size_t)b*4); lsym=malloc((size_t)b);
    int *ef=calloc(N,4),*lf=calloc(N,4);
    for(int s=0;s<N;s++)for(int i=n->arc_start[s];i<n->arc_start[s+1];i++){
        Arc*ar=&n->arcs[i]; int o=ar->out; if(o==at) continue;
        if(o==0) et[es[s]+ef[s]++]=ar->target;
        else{long p=ls[s]+lf[s]++; lt[p]=ar->target; lsym[p]=(unsigned char)dense_of[o];}}
    free(n->arcs); n->arcs=NULL; free(ec);free(lc);free(ef);free(lf);
    mark=calloc(N,1); stk=malloc((size_t)N*4);

    arena_cap=1<<22; arena=malloc(arena_cap*4); arena_n=0;
    hcap=1<<22; hmask=hcap-1; hkey=calloc(hcap,8); hval=malloc(hcap*4);
    dfa_cap=1<<20; dfa_off=malloc(dfa_cap*sizeof(size_t)); dfa_len=malloc(dfa_cap*4); dfa_final=malloc(dfa_cap); dfa_n=0;

    int *tmp=malloc((size_t)N*4); int tc=1; tmp[0]=0; closure(tmp,&tc); unmark(tmp,tc);
    int isnew; intern(tmp,tc,&isnew);

    /* transition table, grown as we go */
    size_t trcap=1<<22; int *tr=malloc(trcap*4); size_t trn=0;
    size_t *tr_off=malloc(dfa_cap*sizeof(size_t)); int *tr_len=malloc(dfa_cap*4);
    int **buckets=malloc(nsym*sizeof(int*)); int *bcnt=malloc(nsym*4);
    for(int i=0;i<nsym;i++) buckets[i]=malloc((size_t)N*4);
    clock_t t0=clock(); size_t done=0; long long totarcs=0;
    while(done<dfa_n){
        size_t d=done++;
        if(d%200000==0) fprintf(stderr,"  processed %zu / %zu dfa states, %lld arcs, %.0fs\n", d, dfa_n, totarcs, (double)(clock()-t0)/CLOCKS_PER_SEC);
        int cnt=dfa_len[d]; int *set=arena+dfa_off[d];
        memset(bcnt,0,nsym*4);
        for(int i=0;i<cnt;i++){int s=set[i];
            for(long k=ls[s];k<ls[s+1];k++){int sy=lsym[k],t=lt[k];
                if(!mark[t]){ /* mark is per-symbol; use per-symbol marking below instead */ }
                buckets[sy][bcnt[sy]++]=t; } }
        if(dfa_n>=dfa_cap){ /* keep parallel arrays in sync */ }
        size_t myoff=trn; int mylen=0;
        for(int sy=0;sy<nsym;sy++){
            int bc=bcnt[sy]; if(!bc) continue;
            int *bk=buckets[sy]; int u=0;
            for(int i=0;i<bc;i++){int t=bk[i]; if(!mark[t]){mark[t]=1; bk[u++]=t;}}
            unmark(bk,u);
            int uc=u; closure(bk,&uc); unmark(bk,uc);
            size_t before=dfa_n;
            int tgt=intern(bk,uc,&isnew);
            if(dfa_n>before && dfa_n>=dfa_cap-1){ }
            if(trn+2>trcap){ trcap*=2; tr=realloc(tr,trcap*4); }
            tr[trn++]=sy; tr[trn++]=tgt; mylen++; totarcs++;
            set=arena+dfa_off[d]; /* arena may have moved */
            if(dfa_n>=dfa_cap){ dfa_cap*=2;
                dfa_off=realloc(dfa_off,dfa_cap*sizeof(size_t)); dfa_len=realloc(dfa_len,dfa_cap*4);
                dfa_final=realloc(dfa_final,dfa_cap);
                tr_off=realloc(tr_off,dfa_cap*sizeof(size_t)); tr_len=realloc(tr_len,dfa_cap*4); }
        }
        if(d>=dfa_cap){fprintf(stderr,"overflow\n");exit(3);}
        tr_off[d]=myoff; tr_len[d]=mylen;
        if(dfa_n>30000000){ fprintf(stderr,"ABORT: >30M states, determinization blew up\n"); exit(4); }
    }
    fprintf(stderr,"DFA: %zu states, %lld arcs, %.0fs\n", dfa_n, totarcs, (double)(clock()-t0)/CLOCKS_PER_SEC);
    /* write raw DFA */
    FILE *f=fopen(argv[2],"wb");
    fwrite(&dfa_n,8,1,f); fwrite(&totarcs,8,1,f); fwrite(&nsym,4,1,f);
    for(int i=0;i<nsym;i++){ unsigned char L=strlen(symname[i]); fwrite(&L,1,1,f); fwrite(symname[i],L,1,f); }
    for(size_t d=0;d<dfa_n;d++){ fwrite(&tr_len[d],4,1,f); fwrite(&dfa_final[d],1,1,f);
        fwrite(tr+tr_off[d],4,(size_t)tr_len[d]*2,f); }
    fclose(f);
    fprintf(stderr,"wrote %s\n", argv[2]);
    return 0;
}
