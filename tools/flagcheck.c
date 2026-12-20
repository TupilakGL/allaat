/* Acceptance test on the lower (surface) projection, treating flag diacritics
   (@...@) as epsilon. Flag CONSTRAINTS are therefore not enforced, so this
   slightly overgenerates — fine for measuring lexical coverage. */
#include "fomanet.h"
static Net*n; static int N; static int *es,*et,*ls,*lt; static short*lsym;
static unsigned char*mark; static int*stk;
static int isflag(Net*n,int s){ const char*x=n->sigma[s];
    return x && x[0]=='@' && x[strlen(x)-1]=='@'; }
static void closure(int*set,int*cnt){int sp=0;
    for(int i=0;i<*cnt;i++){int s=set[i];if(!mark[s]){mark[s]=1;stk[sp++]=s;}}
    int out=0; while(sp){int s=stk[--sp];set[out++]=s;
        for(int k=es[s];k<es[s+1];k++){int t=et[k];if(!mark[t]){mark[t]=1;stk[sp++]=t;}}} *cnt=out;}
static void unmark(int*s,int c){for(int i=0;i<c;i++)mark[s[i]]=0;}
int main(int argc,char**argv){
    n=net_read(argv[1]); N=n->nstates;
    int*ec=calloc(N+1,4),*lc=calloc(N+1,4);
    for(int s=0;s<N;s++)for(int i=n->arc_start[s];i<n->arc_start[s+1];i++){
        int o=n->arcs[i].out; (o==0||isflag(n,o) ? ec:lc)[s]++; }
    es=malloc((N+1)*4);ls=malloc((N+1)*4); long a=0,b=0;
    for(int s=0;s<N;s++){es[s]=a;a+=ec[s];ls[s]=b;b+=lc[s];} es[N]=a;ls[N]=b;
    et=malloc((size_t)a*4);lt=malloc((size_t)b*4);lsym=malloc((size_t)b*2);
    int*ef=calloc(N,4),*lf=calloc(N,4);
    for(int s=0;s<N;s++)for(int i=n->arc_start[s];i<n->arc_start[s+1];i++){
        Arc*ar=&n->arcs[i];int o=ar->out;
        if(o==0||isflag(n,o)) et[es[s]+ef[s]++]=ar->target;
        else{long p=ls[s]+lf[s]++;lt[p]=ar->target;lsym[p]=(short)o;}}
    fprintf(stderr,"lower projection: %ld eps(+flags), %ld labelled\n",a,b);
    mark=calloc(N,1);stk=malloc((size_t)N*4);
    char line[512];
    while(fgets(line,sizeof line,stdin)){
        size_t L=strlen(line); while(L&&(line[L-1]=='\n'||line[L-1]=='\r')) line[--L]=0;
        if(!L) continue;
        int*cur=malloc((size_t)N*4);int cc=1;cur[0]=0; closure(cur,&cc);unmark(cur,cc);
        int ok=1;
        for(const char*p=line;*p;){int LL=1;unsigned char c=*(const unsigned char*)p;
            if(c>=0xF0)LL=4;else if(c>=0xE0)LL=3;else if(c>=0xC0)LL=2;
            int*nx=malloc((size_t)N*4);int nc=0;
            for(int i=0;i<cc;i++){int s=cur[i];
                for(int k=ls[s];k<ls[s+1];k++){char*sy=n->sigma[lsym[k]];
                    if(sy&&(int)strlen(sy)==LL&&!strncmp(sy,p,LL)){int t=lt[k];if(!mark[t]){mark[t]=1;nx[nc++]=t;}}}}
            unmark(nx,nc);closure(nx,&nc);unmark(nx,nc);
            free(cur);cur=nx;cc=nc;p+=LL; if(!cc){ok=0;break;}}
        int fin=0; for(int i=0;i<cc;i++) if(n->final[cur[i]]) fin=1;
        printf("%s\t%d\n",line,(ok&&fin)?1:0);
        free(cur);
    }
    return 0;
}
