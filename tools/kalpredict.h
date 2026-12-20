/* Shared prediction logic for the C reference tools (predict, kalbatch).
   Factored into one header after the two once drifted apart — the Swift port
   is verified byte-identical against THIS, so there must be exactly one of it.

   Case-aware completion:
   The keyboard auto-capitalises sentence starts, but the corpus stores common
   words lowercase, so a byte-exact lookup gives the first word of every
   sentence no predictions ("Illoqarfi" -> nothing). Every query therefore
   also runs with the first character case-folded, and those hits are shown
   re-capitalised to match what the user typed. The same fold, in the other
   direction, lets a lowercase prefix reach proper nouns ("nuum" -> Nuummi). */
#ifndef KALPREDICT_H
#define KALPREDICT_H
#include "kaldfa.h"
#include "kalfreq.h"
#include "kalbigram.h"
#include "kalcase.h"

typedef struct { char w[96]; uint32_t c; int morph; } Cand;

static int cand_better(const Cand*x,const Cand*y){
    if(x->c!=y->c) return x->c > y->c;
    size_t lx=strlen(x->w),ly=strlen(y->w);
    if(lx!=ly) return lx < ly;
    return strcmp(x->w,y->w) < 0;
}
/* top-`want` insertion with dedupe on the display form (the same word can
   arrive from both the as-typed and the case-folded scan) */
static int cand_insert(Cand*out,int n,int want,const Cand*c){
    for(int i=0;i<n;i++){
        if(!strcmp(out[i].w,c->w)){
            if(c->c<=out[i].c) return n;
            Cand keep=*c;
            memmove(&out[i],&out[i+1],(size_t)(n-1-i)*sizeof(Cand));
            n--;
            return cand_insert(out,n,want,&keep);
        }
    }
    if(n==want && !cand_better(c,&out[n-1])) return n;
    int pos = (n<want) ? n : n-1;
    while(pos>0 && cand_better(c,&out[pos-1])){ out[pos]=out[pos-1]; pos--; }
    out[pos]=*c;
    return n<want ? n+1 : n;
}
/* scan the corpus range for `prefix`; recap!=0 overwrites each hit's first
   character with `recap` (same byte length by construction, see kalcase.h) */
static int corpus_scan(const Freq*f,const char*prefix,int pl,
                       const char*recap,int recaplen,
                       Cand*out,int n,int want){
    Cand c; c.morph=0;
    for(uint32_t i=freq_lower(f,prefix,pl); i<f->n; i++){
        int L=freq_len(f,i);
        if(L<pl || memcmp(freq_word(f,i),prefix,pl)) break;
        if(L==pl) continue;                     /* the prefix itself */
        if(L>=96) continue;
        memcpy(c.w,freq_word(f,i),L); c.w[L]=0;
        if(recaplen) memcpy(c.w,recap,recaplen);
        c.c=f->cnt[i];
        n=cand_insert(out,n,want,&c);
    }
    return n;
}
static KalWN kp_heap[KAL_WCAP+64];
static char  kp_mbuf[64][96];
typedef struct { char w[96]; int cost, proper; } KpM;

/* Ranked completions of one spelling of the prefix. Each carries its *total*
   cost — the prefix's own plus the completion's — so the as-typed and the
   case-folded searches can be merged on one scale. */
static int morph_search(const Kal*k,const char*prefix,
                        const char*recap,int recaplen,int proper,
                        KpM*res,int want,int maxextra){
    uint32_t u,c; int pc;
    if(kal_wwalk(k,prefix,&u,&c,&pc)) return 0;      /* not a possible prefix */
    int costs[64];
    int nm=kal_wcomplete(k,u,c,prefix,kp_mbuf,costs,want>64?64:want,maxextra,kp_heap);
    for(int j=0;j<nm;j++){
        if(recaplen) memcpy(kp_mbuf[j],recap,recaplen);
        snprintf(res[j].w,96,"%s",kp_mbuf[j]); res[j].cost=pc+costs[j]; res[j].proper=proper;
    }
    return nm;
}
static int kpm_better(const KpM*x,const KpM*y){
    if(kal_rank_w){
        /* A name reached from a lowercase spelling (or a capitalised word
           when the lowercase one exists) pays one cost unit: typing "illu"
           means illut before Illum. */
        int sx=(x->cost+x->proper*kal_rank_p)*kal_rank_w+(int)strlen(x->w)*kal_rank_l;
        int sy=(y->cost+y->proper*kal_rank_p)*kal_rank_w+(int)strlen(y->w)*kal_rank_l;
        if(sx!=sy) return sx<sy;
    }
    if(x->cost!=y->cost) return x->cost<y->cost;
    if(x->proper!=y->proper) return x->proper<y->proper;   /* common words win a tie */
    size_t lx=strlen(x->w),ly=strlen(y->w);
    if(lx!=ly) return lx<ly;
    return strcmp(x->w,y->w)<0;
}
/* Morphology, ranked by how each word is built: cheapest analysis first,
   then words found from a lowercase spelling before those found from a
   capitalised one, then shorter, then bytewise. A tie goes to the common
   word because the keyboard capitalises sentence starts itself: "Angut" is
   far more often "angut" than a name. Folding: a capitalised prefix also reaches
   lowercase words (shown re-capitalised), and a lowercase one reaches proper
   nouns ("nuum" -> Nuummi). Both searches are merged by total cost. */
static int morph_fill(const Kal*k,const char*prefix,
                      const char*var,int varlen,int upper,
                      Cand*out,int n,int want,int maxextra){
    KpM r[128]; int nr=0;
    int w=want>64?64:want;
    nr+=morph_search(k,prefix,NULL,0,upper,r+nr,w,maxextra);
    if(varlen) nr+=morph_search(k,var, upper?prefix:NULL, upper?kal_c1len(prefix):0, !upper, r+nr,w,maxextra);
    for(int i=1;i<nr;i++){ KpM x=r[i]; int j=i; while(j>0 && kpm_better(&x,&r[j-1])){ r[j]=r[j-1]; j--; } r[j]=x; }
    for(int j=0;j<nr&&n<want;j++){
        int dup=0;
        for(int i=0;i<n;i++) if(!strcmp(out[i].w,r[j].w)){dup=1;break;}
        if(dup) continue;
        snprintf(out[n].w,96,"%s",r[j].w); out[n].c=0; out[n].morph=1; n++;
    }
    return n;
}
static int kal_predict(const Kal*k,const Freq*f,const char*prefix,Cand*out,int want){
    int pl=(int)strlen(prefix);
    if(!pl || pl>=90) return 0;
    int upper=kal_is_upper_first(prefix);
    char var[100]; int varlen=0;
    { char v[4]; int vl=kal_variant_first(prefix, upper, v);
      if(vl){ memcpy(var,prefix,pl); var[pl]=0; memcpy(var,v,vl); varlen=pl; } }

    int n=0;
    n=corpus_scan(f,prefix,pl,NULL,0,out,n,want);
    if(varlen){
        /* folded scan; when the user typed a capital, show its hits capitalised */
        n=corpus_scan(f,var,varlen, upper?prefix:NULL, upper?kal_c1len(prefix):0,
                      out,n,want);
    }
    if(n<want) n=morph_fill(k,prefix,var,varlen,upper,out,n,want,7);
    return n;
}
/* next-word prediction from bigrams; falls back to the case-folded form of
   `word` when the as-typed form has no continuations */
static int kal_next(const Freq*f,const Bg*b,const char*word,Cand*out,int want){
    if(!b || !b->nleft) return 0;
    int n=0;
    for(int attempt=0; attempt<2 && n==0; attempt++){
        char q[100]; int ql=(int)strlen(word);
        if(ql==0||ql>=96) return 0;
        memcpy(q,word,ql+1);
        if(attempt==1){
            char v[4]; int vl=kal_variant_first(word,kal_is_upper_first(word),v);
            if(!vl) break;
            memcpy(q,v,vl);
        }
        uint32_t i=freq_lower(f,q,ql);
        if(!(i<f->n && freq_len(f,i)==ql && !memcmp(freq_word(f,i),q,ql))) continue;
        int li=bg_find(b,i);
        if(li<0) continue;
        for(uint32_t p=b->off[li]; p<b->off[li+1] && n<want; p++){
            uint32_t r=b->pairs[2*p], c=b->pairs[2*p+1];
            int L=freq_len(f,r); if(L>=96) continue;
            memcpy(out[n].w,freq_word(f,r),L); out[n].w[L]=0;
            out[n].c=c; out[n].morph=0; n++;
        }
    }
    return n;
}
#endif
