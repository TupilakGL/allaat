/* Ranked Greenlandic prediction: corpus frequency first, morphology for the tail.
     usage: rank kal.dfa kal.freq <prefix> ...
   The corpus covers what people actually type; the automaton covers the
   infinite agglutinative tail the corpus can never contain. */
#include "kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <time.h>

typedef struct { char *w; long c; } FW;
static FW *fw; static size_t nfw;

static int cmpw(const void*a,const void*b){ return strcmp(((const FW*)a)->w,((const FW*)b)->w); }

static void load_freq(const char*path){
    FILE*f=fopen(path,"rb"); if(!f){perror(path);exit(1);}
    size_t cap=1<<16; fw=malloc(cap*sizeof(FW)); nfw=0;
    char line[512];
    while(fgets(line,sizeof line,f)){
        char*t=strchr(line,'\t'); if(!t)continue; *t=0;
        if(nfw>=cap){cap*=2;fw=realloc(fw,cap*sizeof(FW));}
        fw[nfw].w=strdup(line); fw[nfw].c=atol(t+1); nfw++;
    }
    fclose(f);
    qsort(fw,nfw,sizeof(FW),cmpw);   /* sorted for prefix range search */
}
/* first index whose word >= prefix */
static size_t lower_bound(const char*p){
    size_t lo=0,hi=nfw;
    while(lo<hi){size_t m=(lo+hi)/2; if(strcmp(fw[m].w,p)<0) lo=m+1; else hi=m;}
    return lo;
}
typedef struct { char w[96]; long c; int src; } Cand;
static int cmpcand(const void*a,const void*b){
    const Cand*x=a,*y=b;
    if(x->c!=y->c) return x->c<y->c?1:-1;         /* frequency desc */
    size_t lx=strlen(x->w),ly=strlen(y->w);
    if(lx!=ly) return lx<ly?-1:1;                 /* then shorter first */
    return strcmp(x->w,y->w);
}
/* shortest-first completions straight from the automaton */
typedef struct { char s[96]; int len; uint32_t st; } QN;
static int fst_complete(const Kal*k,const char*prefix,Cand*out,int maxout,int maxextra){
    int32_t s=0;
    for(const char*p=prefix;*p;){int L=1;unsigned char c=*(const unsigned char*)p;
        if(c>=0xF0)L=4;else if(c>=0xE0)L=3;else if(c>=0xC0)L=2;
        s=kal_step(k,(uint32_t)s,p,L); if(s<0) return 0; p+=L;}
    static QN q[200000]; size_t qh=0,qt=0; int found=0;
    q[qt].len=0;q[qt].s[0]=0;q[qt].st=(uint32_t)s;qt++;
    while(qh<qt && found<maxout){
        QN n=q[qh++]; KalState st; kal_state(k,n.st,&st);
        if(st.final && n.len>0){ snprintf(out[found].w,96,"%s%s",prefix,n.s);
            out[found].c=0; out[found].src=1; found++; }
        if(n.len>=maxextra) continue;
        const uint8_t*set=k->setptr[st.setid]; uint8_t cnt=*set++;
        for(uint8_t j=0;j<cnt&&qt<200000-1;j++){uint8_t sid=set[j]; int L=k->symlen[sid];
            if(n.len+L>=90) continue;
            QN*nn=&q[qt++]; memcpy(nn->s,n.s,n.len); memcpy(nn->s+n.len,k->symptr[sid],L);
            nn->len=n.len+L; nn->s[nn->len]=0; nn->st=(uint32_t)st.tgt[kal_idx(&st,j)];}
    }
    return found;
}
static int predict(const Kal*k,const char*prefix,Cand*out,int want){
    int n=0;
    size_t i=lower_bound(prefix); size_t pl=strlen(prefix);
    Cand *pool=malloc(sizeof(Cand)*4096); int np=0;
    for(; i<nfw && np<4096 && !strncmp(fw[i].w,prefix,pl); i++){
        if(strlen(fw[i].w)==pl) continue;             /* the prefix itself */
        snprintf(pool[np].w,96,"%s",fw[i].w); pool[np].c=fw[i].c; pool[np].src=0; np++;
    }
    qsort(pool,np,sizeof(Cand),cmpcand);
    for(int j=0;j<np&&n<want;j++) out[n++]=pool[j];
    free(pool);
    if(n<want){                                       /* fill from morphology */
        Cand fst[64]; int nf=fst_complete(k,prefix,fst,64,7);
        for(int j=0;j<nf&&n<want;j++){
            int dup=0; for(int m=0;m<n;m++) if(!strcmp(out[m].w,fst[j].w)){dup=1;break;}
            if(!dup) out[n++]=fst[j];
        }
    }
    return n;
}
int main(int argc,char**argv){
    int fd=open(argv[1],O_RDONLY); struct stat st; fstat(fd,&st);
    const uint8_t*buf=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
    Kal k; if(kal_open(&k,buf,st.st_size)){fprintf(stderr,"bad dfa\n");return 1;}
    load_freq(argv[2]);
    fprintf(stderr,"%zu corpus forms, %u automaton states\n\n",nfw,k.nstates);
    Cand out[16];
    for(int i=3;i<argc;i++){
        int n=predict(&k,argv[i],out,8);
        printf("=== \"%s\"\n",argv[i]);
        for(int j=0;j<n;j++)
            printf("   %-34s %s\n",out[j].w, out[j].src? "· morphology" : "");
        printf("\n");
    }
    const char*b[]={"illoqarfi","oqarp","atuar","nuannaar","qimmi","kalaal","inu","naalak"};
    clock_t t0=clock(); for(int r=0;r<500;r++) for(int i=0;i<8;i++) predict(&k,b[i],out,8);
    fprintf(stderr,"%.3f ms per ranked prediction\n",1000.0*(clock()-t0)/CLOCKS_PER_SEC/4000);
    return 0;
}
