#include "dfa.h"
int main(int argc,char**argv){
    Dfa*d=dfa_read(argv[1]);
    fprintf(stderr,"dfa: %zu states, %lld arcs, %d symbols\n",d->nst,d->narc,d->nsym);
    const char*good[]={"illu","Nuuk","illoqarfik","illoqarfimmi","oqarpoq","kalaallisut",
                       "pissanganartumik","qimmit","nuannaarpoq","atuarfik","inuit","angut",
                       "aningaasat","naalakkersuisut","oqaasileriffik",NULL};
    const char*bad[]={"asdfgh","qqqqq","xyzzy","illoqarfikk","zzzz",NULL};
    int ok=0,tot=0;
    for(int i=0;good[i];i++){int a=dfa_accepts(d,good[i]);tot++;ok+=a;printf("  %-20s %s\n",good[i],a?"OK":"*** REJECTED ***");}
    printf("  ---\n");
    for(int i=0;bad[i];i++){int a=dfa_accepts(d,bad[i]);printf("  %-20s %s\n",bad[i],a?"*** ACCEPTED ***":"rejected (good)");}
    printf("valid words accepted: %d/%d\n",ok,tot);
    /* per-symbol arc counts */
    long cnt[256]={0};
    for(long long k=0;k<d->narc;k++) cnt[d->asym[k]]++;
    printf("\n--- arcs by symbol (top 40) ---\n");
    int idx[256]; for(int i=0;i<d->nsym;i++) idx[i]=i;
    for(int i=0;i<d->nsym;i++)for(int j=i+1;j<d->nsym;j++) if(cnt[idx[j]]>cnt[idx[i]]){int t=idx[i];idx[i]=idx[j];idx[j]=t;}
    long long core=0,noncore=0;
    for(int i=0;i<40&&i<d->nsym;i++) printf("  %-4s %ld\n",d->sym[idx[i]],cnt[idx[i]]);
    const char*CORE="aefgijklmnopqrstuv&";
    for(int i=0;i<d->nsym;i++){
        const char*s=d->sym[i];
        int is_core = strlen(s)==1 && strchr(CORE,s[0]) && s[0]!='&';
        if(is_core) core+=cnt[i]; else noncore+=cnt[i];
    }
    printf("\ncore Greenlandic-letter arcs: %lld   other (caps/digits/foreign/punct): %lld\n",core,noncore);
    /* fanout histogram */
    long h[9]={0};
    for(size_t s=0;s<d->nst;s++){size_t n=d->aoff[s+1]-d->aoff[s];
        h[n==0?0:n<=2?1:n<=4?2:n<=8?3:n<=16?4:n<=24?5:n<=32?6:n<=64?7:8]++;}
    const char*lbl[]={"0","1-2","3-4","5-8","9-16","17-24","25-32","33-64","65+"};
    printf("\n--- state fanout ---\n");
    for(int i=0;i<9;i++) printf("  %-6s %ld\n",lbl[i],h[i]);
    return 0;
}
