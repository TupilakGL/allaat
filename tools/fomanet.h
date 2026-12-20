/* Minimal reader for foma's "##foma-net 1.0##" text serialization. */
#ifndef FOMANET_H
#define FOMANET_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { int in, out, target; } Arc;

typedef struct {
    int nstates, narcs, nsigma;
    char **sigma;        /* sigma[i] = symbol string, may be NULL */
    int  *arc_start;     /* nstates+1 offsets into arcs */
    Arc  *arcs;
    unsigned char *final;
} Net;

static char *xstrdup(const char *s){ char *p = malloc(strlen(s)+1); strcpy(p,s); return p; }

static Net *net_read(const char *path){
    FILE *f = fopen(path,"rb");
    if(!f){ perror(path); exit(1); }
    static char buf[1<<16];
    Net *n = calloc(1,sizeof(Net));
    int mode = 0; /* 1=props 2=sigma 3=states */
    /* pass 1: props + sigma, and count arcs per state */
    int *cnt = NULL;
    long line = 0;
    int cur_state = -1;
    while (fgets(buf,sizeof buf,f)) {
        line++;
        if (buf[0]=='#' && buf[1]=='#') {
            if (!strncmp(buf,"##props##",9)) mode=1;
            else if (!strncmp(buf,"##sigma##",9)) mode=2;
            else if (!strncmp(buf,"##states##",10)) {
                mode=3;
                cnt = calloc(n->nstates+1,sizeof(int));
                n->final = calloc(n->nstates+1,1);
            }
            else if (!strncmp(buf,"##end##",7)) break;
            else mode=0;
            continue;
        }
        if (mode==1) {
            int arity,arccount,statecount;
            sscanf(buf,"%d %d %d",&arity,&arccount,&statecount);
            n->narcs = arccount; n->nstates = statecount;
            n->nsigma = 0;
            n->sigma = calloc(8192,sizeof(char*));
            mode = 0;
        } else if (mode==2) {
            char *sp = strchr(buf,' ');
            if(!sp) continue;
            *sp = 0;
            int id = atoi(buf);
            char *val = sp+1;
            size_t L = strlen(val);
            while (L && (val[L-1]=='\n'||val[L-1]=='\r')) val[--L]=0;
            if (id >= 0 && id < 8192) { n->sigma[id] = xstrdup(val); if (id+1 > n->nsigma) n->nsigma = id+1; }
        } else if (mode==3) {
            int a,b,c,d,e;
            int k = sscanf(buf,"%d %d %d %d %d",&a,&b,&c,&d,&e);
            if (k==5){ if(a<0) break; cur_state=a; n->final[a]=(char)e; if(b>=0) cnt[a]++; }
            else if (k==4){ cur_state=a; n->final[a]=(char)d; if(b>=0) cnt[a]++; }
            else if (k==3||k==2){ cnt[cur_state]++; }
        }
    }
    /* prefix sums */
    n->arc_start = malloc((n->nstates+1)*sizeof(int));
    int acc=0;
    for (int i=0;i<n->nstates;i++){ n->arc_start[i]=acc; acc+=cnt[i]; }
    n->arc_start[n->nstates]=acc;
    n->arcs = malloc((size_t)acc*sizeof(Arc));
    int *fill = calloc(n->nstates,sizeof(int));
    /* pass 2 */
    rewind(f); mode=0; cur_state=-1;
    while (fgets(buf,sizeof buf,f)) {
        if (buf[0]=='#' && buf[1]=='#') {
            if (!strncmp(buf,"##states##",10)) mode=3;
            else if (!strncmp(buf,"##end##",7)) break;
            else if (mode==3) {} else mode=0;
            continue;
        }
        if (mode!=3) continue;
        int a,b,c,d,e;
        int k = sscanf(buf,"%d %d %d %d %d",&a,&b,&c,&d,&e);
        int in,out,tgt,st;
        if (k==5){ if(a<0) break; st=a; in=b; out=c; tgt=d; }
        else if (k==4){ st=a; in=b; out=b; tgt=c; }
        else if (k==3){ st=cur_state; in=a; out=b; tgt=c; }
        else if (k==2){ st=cur_state; in=a; out=a; tgt=b; }
        else continue;
        cur_state = st;
        if (in < 0 || tgt < 0) continue;
        Arc *ar = &n->arcs[n->arc_start[st] + fill[st]++];
        ar->in=in; ar->out=out; ar->target=tgt;
    }
    free(cnt); free(fill);
    fclose(f);
    return n;
}
#endif
