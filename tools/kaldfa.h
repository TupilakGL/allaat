/* KALDFA03: compact, mmap-able, weighted surface automaton for Kalaallisut.
   Layout (little-endian) — see build_wkaldfa.c for the full description:
     magic[8] "KALDFA03"
     u32 nstates, nsets, nsym, nwvecs, wbits, reserved
     u64 off_sym, off_sets, off_dist, off_cbits, off_wvec, off_index, off_data
     symbols, label-sets, dist[nstates], cbits[nstates], weight vectors,
     index[nstates] (u32), data
   data per state: u16 setid, u8 flags(bit0=final), varint k,
     k * varint(zigzag delta target), packed ceil(log2 k)-bit target indices,
     varint m, varint L, L * varint wvec id, m copy records.

   The plain automaton (states, arcs, finality) is what acceptance and stepping
   use. Ranked completion additionally tracks a *copy* of each state: copies
   differ only in the morphological weights ahead of them, and a copy record
   gives its arc weights and, per arc, which copy of the target is reached.
   Weights are pushed, so a completion's cost is the sum after the prefix. */
#ifndef KALDFA_H
#define KALDFA_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

typedef struct {
    const uint8_t *base; size_t size;
    uint32_t nstates, nsets, nsym;
    const uint8_t *sym, *sets, *data, *dist, *cbits, *wvec;
    const uint32_t *index;
    uint32_t nwvecs;
    const uint8_t *symptr[256]; uint8_t symlen[256];
    const uint8_t *setptr[65536];
    const uint8_t **wvptr;               /* nwvecs pointers to (u8 n, n weights) */
} Kal;

static inline uint64_t kv_read(const uint8_t **p){
    uint64_t v=0; int sh=0; uint8_t b;
    do { b=*(*p)++; v |= (uint64_t)(b&0x7f)<<sh; sh+=7; } while(b&0x80);
    return v;
}
static inline int64_t kv_zz(uint64_t z){ return (int64_t)(z>>1) ^ -(int64_t)(z&1); }

static int kal_open(Kal *k, const uint8_t *buf, size_t size){
    if(size<88 || memcmp(buf,"KALDFA03",8)) return -1;
    k->base=buf; k->size=size;
    const uint32_t *h=(const uint32_t*)(buf+8);
    k->nstates=h[0]; k->nsets=h[1]; k->nsym=h[2]; k->nwvecs=h[3];
    const uint64_t *o=(const uint64_t*)(buf+32);
    k->sym=buf+o[0]; k->sets=buf+o[1]; k->dist=buf+o[2]; k->cbits=buf+o[3];
    k->wvec=buf+o[4]; k->index=(const uint32_t*)(buf+o[5]); k->data=buf+o[6];
    if(o[6]>size || k->nsets>65536 || k->nsym>256) return -1;
    const uint8_t *p=k->sym;
    for(uint32_t i=0;i<k->nsym;i++){ k->symlen[i]=*p++; k->symptr[i]=p; p+=k->symlen[i]; }
    p=k->sets;
    for(uint32_t i=0;i<k->nsets;i++){ k->setptr[i]=p; uint8_t n=*p++; p+=n; }
    k->wvptr=malloc(sizeof(uint8_t*)*(k->nwvecs?k->nwvecs:1));
    p=k->wvec;
    for(uint32_t i=0;i<k->nwvecs;i++){ k->wvptr[i]=p; p+=1+*p; }
    return 0;
}
/* decode one state */
typedef struct { uint16_t setid; int final; uint32_t k, n, bits;
                 const uint8_t *idxbits, *copies; int32_t tgt[256]; } KalState;

static void kal_state(const Kal *k, uint32_t s, KalState *st){
    const uint8_t *p = k->data + k->index[s];
    st->setid = (uint16_t)(p[0] | (p[1]<<8)); p+=2;
    uint8_t flags=*p++; st->final = flags&1;
    st->n = *k->setptr[st->setid];
    st->k = (uint32_t)kv_read(&p);
    for(uint32_t i=0;i<st->k;i++){
        int64_t d = kv_zz(kv_read(&p));
        st->tgt[i] = (int32_t)((int64_t)s + d);
    }
    uint32_t bits=0; while((1u<<bits) < st->k) bits++;
    st->bits=bits; st->idxbits=p;
    st->copies = p + (bits ? ((size_t)st->n*bits+7)/8 : 0);
}
static inline uint32_t kal_idx(const KalState *st, uint32_t j){
    if(!st->bits) return 0;
    uint64_t bit = (uint64_t)j*st->bits;
    uint64_t byte = bit>>3; uint32_t off = bit&7;
    uint64_t w = 0; memcpy(&w, st->idxbits+byte, 8);
    return (uint32_t)((w>>off) & ((1u<<st->bits)-1));
}
/* follow symbol id; -1 if none */
static int32_t kal_step_sym(const Kal *k, uint32_t s, uint8_t symid){
    KalState st; kal_state(k,s,&st);
    const uint8_t *set = k->setptr[st.setid]; uint8_t n=*set++;
    for(uint8_t j=0;j<n;j++) if(set[j]==symid) return st.tgt[kal_idx(&st,j)];
    return -1;
}
static int kal_symid(const Kal *k, const char *s, int len){
    for(uint32_t i=0;i<k->nsym;i++)
        if(k->symlen[i]==len && !memcmp(k->symptr[i],s,len)) return (int)i;
    return -1;
}
static int32_t kal_step(const Kal *k, uint32_t s, const char *chr, int len){
    int id=kal_symid(k,chr,len); if(id<0) return -1;
    return kal_step_sym(k,s,(uint8_t)id);
}
static int kal_accepts(const Kal *k, const char *w){
    int32_t s=0;
    for(const char *p=w;*p;){ int L=1; unsigned char c=*(const unsigned char*)p;
        if(c>=0xF0)L=4; else if(c>=0xE0)L=3; else if(c>=0xC0)L=2;
        s=kal_step(k,(uint32_t)s,p,L); if(s<0) return 0; p+=L; }
    KalState st; kal_state(k,(uint32_t)s,&st); return st.final;
}
/* ---- completion ----------------------------------------------------------

   Fanout is ~27, so a blind walk to depth 7 is exponential (531k nodes at
   depth 4 alone) and truncating it silently returns non-shortest answers.
   `dist` makes the search exact: a branch is entered only when it can still
   reach a final state inside the remaining budget.                          */

typedef struct { char s[96]; int len; uint32_t st; } KalQN;

static inline uint8_t kal_dist(const Kal *k, uint32_t s){ return k->dist[s]; }

/* Shortest-first completions of `prefix`. Returns the number written. */
static int kal_complete(const Kal *k, const char *prefix, char out[][96],
                        int maxout, int maxextra, KalQN *q, int qcap){
    int32_t s = 0;
    for(const char *p=prefix; *p; ){
        int L=1; unsigned char c=*(const unsigned char*)p;
        if(c>=0xF0)L=4; else if(c>=0xE0)L=3; else if(c>=0xC0)L=2;
        s = kal_step(k,(uint32_t)s,p,L);
        if(s<0) return -1;                 /* not a possible Greenlandic prefix */
        p += L;
    }
    int qh=0, qt=0, found=0;
    q[qt].len=0; q[qt].s[0]=0; q[qt].st=(uint32_t)s; qt++;
    while(qh<qt && found<maxout){
        KalQN n = q[qh++];
        KalState st; kal_state(k,n.st,&st);
        if(st.final && n.len>0){ snprintf(out[found],96,"%s%s",prefix,n.s); found++; }
        if(n.len>=maxextra) continue;
        const uint8_t *set=k->setptr[st.setid]; uint8_t cnt=*set++;
        for(uint8_t j=0;j<cnt;j++){
            uint8_t sid=set[j]; int L=k->symlen[sid];
            if(n.len+L>maxextra || n.len+L>=90) continue;
            uint32_t tgt=(uint32_t)st.tgt[kal_idx(&st,j)];
            uint8_t dd=kal_dist(k,tgt);
            if(dd==255 || n.len+L+dd > maxextra) continue;   /* cannot finish in budget */
            if(qt>=qcap) continue;
            KalQN *nn=&q[qt++];
            memcpy(nn->s,n.s,n.len); memcpy(nn->s+n.len,k->symptr[sid],L);
            nn->len=n.len+L; nn->s[nn->len]=0; nn->st=tgt;
        }
    }
    return found;
}
/* ---- weights ------------------------------------------------------------ */

static inline uint32_t kal_bits(const uint8_t *p, uint64_t bit, uint32_t nb){
    if(!nb) return 0;
    uint64_t w; memcpy(&w, p+(bit>>3), 8);
    return (uint32_t)((w >> (bit&7)) & ((1ull<<nb)-1));
}
/* One copy of a decoded state: final weight, and per arc (label order) its
   weight and the copy reached at the target. */
typedef struct { uint32_t fw; uint8_t w[256]; uint16_t tc[256]; } KalCopy;

static void kal_copy(const Kal *k, const KalState *st, uint32_t c, KalCopy *cp){
    const uint8_t *p = st->copies;
    uint64_t m = kv_read(&p); (void)m;
    uint32_t L = (uint32_t)kv_read(&p);
    uint32_t lbits=0; while((1u<<lbits) < L) lbits++;
    const uint8_t *lst = p;
    for(uint32_t i=0;i<L;i++) kv_read(&p);            /* skip to the records */
    uint64_t R = (st->final?4:0) + lbits;
    for(uint32_t j=0;j<st->n;j++) R += k->cbits[st->tgt[kal_idx(st,j)]];
    uint64_t bit = (uint64_t)c * R;
    cp->fw = 0;
    if(st->final){ cp->fw = kal_bits(p,bit,4); bit += 4; }
    uint32_t z = kal_bits(p,bit,lbits); bit += lbits;
    const uint8_t *q = lst; uint64_t id = 0;
    for(uint32_t i=0;i<=z;i++) id = kv_read(&q);
    const uint8_t *wv = k->wvptr[id] + 1;
    for(uint32_t j=0;j<st->n;j++){
        uint32_t nb = k->cbits[st->tgt[kal_idx(st,j)]];
        cp->w[j] = wv[j];
        cp->tc[j] = (uint16_t)kal_bits(p,bit,nb); bit += nb;
    }
}

/* Walk `prefix` tracking copies. Returns 0 and sets (*u,*c,*cost), or -1. */
static int kal_wwalk(const Kal *k, const char *prefix, uint32_t *u, uint32_t *c, int *cost){
    uint32_t s=0, cc=0; int total=0;
    KalState st; KalCopy cp;
    for(const char *p=prefix; *p; ){
        int L=1; unsigned char ch=*(const unsigned char*)p;
        if(ch>=0xF0)L=4; else if(ch>=0xE0)L=3; else if(ch>=0xC0)L=2;
        int id=kal_symid(k,p,L); if(id<0) return -1;
        kal_state(k,s,&st);
        const uint8_t *set=k->setptr[st.setid]; uint8_t n=*set++; int j=-1;
        for(uint8_t x=0;x<n;x++) if(set[x]==id){ j=x; break; }
        if(j<0) return -1;
        kal_copy(k,&st,cc,&cp);
        total += cp.w[j]; cc = cp.tc[j]; s = (uint32_t)st.tgt[kal_idx(&st,j)];
        p += L;
    }
    *u=s; *c=cc; *cost=total; return 0;
}

/* Best-first completion by morphological cost.

   Order is (cost, extra length, bytes) — a total order, because each node is
   a distinct string (the automaton is deterministic) and a word's emission
   node sorts before its expansion node. Any correct heap therefore pops the
   same sequence, which is what lets the Swift port match this exactly.
   Returns the number of completions; costs[] gets each one's suffix cost. */
typedef struct { int cost; uint8_t len, emit; uint16_t c; uint32_t u; char s[40]; } KalWN;
#define KAL_WMAXEXTRA 36

/* Ranking weight: 0 = by cost, length only breaking ties; W > 0 = by
   W*cost + letters, so one unit of cost weighs as much as W extra letters.
   Monotone along any path (cost and length only grow), so the best-first
   search stays exact. */
/* Tuned on 21,246 everyday forms of 2,000 stems (evalpred.c). Costs are in
   half units (morphcost.h): a whole unit weighs 5/3 of a letter, and a name
   reached by case folding pays 2 whole units (4 half units). */
static int kal_rank_w = 5, kal_rank_l = 6;      /* score = w*cost + l*letters; w=0: cost only */
static int kal_rank_p = 4;                     /* half units a name pays when reached by case folding */
static inline int kalwn_score(const KalWN *a){ return kal_rank_w ? a->cost*kal_rank_w + a->len*kal_rank_l : a->cost; }
static int kalwn_less(const KalWN *a, const KalWN *b){
    int sa=kalwn_score(a), sb=kalwn_score(b);
    if(sa!=sb) return sa<sb;
    if(a->cost!=b->cost) return a->cost<b->cost;
    if(a->len!=b->len) return a->len<b->len;
    int r=memcmp(a->s,b->s,a->len); if(r) return r<0;
    return a->emit>b->emit;
}
static void kalwn_push(KalWN *h, int *n, const KalWN *x){
    int i=(*n)++; h[i]=*x;
    while(i){ int p=(i-1)/2; if(!kalwn_less(&h[i],&h[p])) break; KalWN t=h[p]; h[p]=h[i]; h[i]=t; i=p; }
}
static KalWN kalwn_pop(KalWN *h, int *n){
    KalWN r=h[0]; h[0]=h[--(*n)]; int i=0;
    for(;;){ int l=2*i+1, m=i;
        if(l<*n && kalwn_less(&h[l],&h[m])) m=l;
        if(l+1<*n && kalwn_less(&h[l+1],&h[m])) m=l+1;
        if(m==i) break; KalWN t=h[m]; h[m]=h[i]; h[i]=t; i=m; }
    return r;
}
#define KAL_WCAP 20000

static int kal_wcomplete(const Kal *k, uint32_t u0, uint32_t c0, const char *prefix,
                         char out[][96], int *costs, int maxout, int maxextra,
                         KalWN *heap){
    if(maxextra>KAL_WMAXEXTRA) maxextra=KAL_WMAXEXTRA;
    int hn=0, found=0, pops=0;
    KalWN r; memset(&r,0,sizeof r); r.u=u0; r.c=(uint16_t)c0;
    kalwn_push(heap,&hn,&r);
    KalState st; KalCopy cp;
    while(hn && found<maxout && pops++<KAL_WCAP){
        KalWN x=kalwn_pop(heap,&hn);
        if(x.emit){
            snprintf(out[found],96,"%s%.*s",prefix,(int)x.len,x.s);
            costs[found]=x.cost; found++; continue;
        }
        kal_state(k,x.u,&st);
        kal_copy(k,&st,x.c,&cp);
        if(st.final && x.len>0 && hn<KAL_WCAP){ KalWN e=x; e.cost+=(int)cp.fw; e.emit=1; kalwn_push(heap,&hn,&e); }
        const uint8_t *set=k->setptr[st.setid]+1;
        for(uint32_t j=0;j<st.n;j++){
            uint8_t sid=set[j]; int L=k->symlen[sid];
            if(x.len+L>maxextra) continue;
            uint32_t t=(uint32_t)st.tgt[kal_idx(&st,j)];
            uint8_t dd=k->dist[t];
            if(dd==255 || x.len+L+dd>maxextra) continue;       /* cannot finish in budget */
            if(hn>=KAL_WCAP) continue;
            KalWN y=x; y.cost+=cp.w[j]; memcpy(y.s+x.len,k->symptr[sid],L); y.len=(uint8_t)(x.len+L);
            y.u=t; y.c=cp.tc[j]; y.emit=0;
            kalwn_push(heap,&hn,&y);
        }
    }
    return found;
}
#endif
