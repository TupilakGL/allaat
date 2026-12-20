#ifndef DFA_H
#define DFA_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
typedef struct {
    size_t nst; long long narc; int nsym;
    char sym[256][8];
    size_t *aoff; unsigned char *asym; int *atgt; unsigned char *fin;
} Dfa;
static Dfa *dfa_read(const char*path){
    FILE*f=fopen(path,"rb"); if(!f){perror(path);exit(1);}
    Dfa*d=calloc(1,sizeof(Dfa));
    fread(&d->nst,8,1,f); fread(&d->narc,8,1,f); fread(&d->nsym,4,1,f);
    for(int i=0;i<d->nsym;i++){unsigned char L;fread(&L,1,1,f);fread(d->sym[i],L,1,f);d->sym[i][L]=0;}
    d->aoff=malloc((d->nst+1)*sizeof(size_t)); d->asym=malloc(d->narc);
    d->atgt=malloc((size_t)d->narc*4); d->fin=malloc(d->nst);
    size_t p=0;
    for(size_t s=0;s<d->nst;s++){int len;fread(&len,4,1,f);fread(&d->fin[s],1,1,f);d->aoff[s]=p;
        for(int k=0;k<len;k++){int sy,tg;fread(&sy,4,1,f);fread(&tg,4,1,f);d->asym[p]=(unsigned char)sy;d->atgt[p]=tg;p++;}}
    d->aoff[d->nst]=p; fclose(f); return d;
}
static int dfa_step(Dfa*d,int s,const char*chr,int L){
    for(size_t k=d->aoff[s];k<d->aoff[s+1];k++){
        const char*sy=d->sym[d->asym[k]];
        if((int)strlen(sy)==L && !strncmp(sy,chr,L)) return d->atgt[k];
    }
    return -1;
}
static int dfa_accepts(Dfa*d,const char*w){
    int s=0;
    for(const char*p=w;*p;){int L=1;unsigned char c=*(unsigned char*)p;
        if(c>=0xF0)L=4;else if(c>=0xE0)L=3;else if(c>=0xC0)L=2;
        s=dfa_step(d,s,p,L); if(s<0) return 0; p+=L;}
    return d->fin[s];
}
#endif
