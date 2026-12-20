/* KALFRQ: sorted word table with counts, mmap-able beside kal.dfa.
     magic[8] "KALFRQ01"
     u32 nwords, u32 bloblen, u32 reserved[2]
     u32 off[nwords+1]     byte offsets into blob
     u32 cnt[nwords]       corpus frequency
     blob                  words, sorted bytewise, concatenated (no separators)
   Words are stored sorted so a prefix maps to a contiguous range. */
#ifndef KALFREQ_H
#define KALFREQ_H
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

typedef struct {
    uint32_t n, bloblen;
    const uint32_t *off, *cnt;
    const char *blob;
} Freq;

static int freq_open(Freq *f, const uint8_t *buf, size_t size){
    if(size < 24 || memcmp(buf,"KALFRQ01",8)) return -1;
    const uint32_t *h=(const uint32_t*)(buf+8);
    f->n=h[0]; f->bloblen=h[1];
    f->off=(const uint32_t*)(buf+24);
    f->cnt=f->off + (f->n+1);
    f->blob=(const char*)(f->cnt + f->n);
    return 0;
}
static inline int freq_len(const Freq*f, uint32_t i){ return (int)(f->off[i+1]-f->off[i]); }
static inline const char* freq_word(const Freq*f, uint32_t i){ return f->blob + f->off[i]; }

/* compare entry i against p (length pl); returns <0,0,>0 like memcmp on the prefix */
static int freq_cmp_prefix(const Freq*f, uint32_t i, const char*p, int pl){
    int L=freq_len(f,i); int n = L<pl?L:pl;
    int c = memcmp(freq_word(f,i), p, n);
    if(c) return c;
    return L<pl ? -1 : 0;          /* shorter-than-prefix sorts before it */
}
/* first index whose word >= prefix */
static uint32_t freq_lower(const Freq*f, const char*p, int pl){
    uint32_t lo=0, hi=f->n;
    while(lo<hi){ uint32_t m=lo+(hi-lo)/2;
        if(freq_cmp_prefix(f,m,p,pl) < 0) lo=m+1; else hi=m; }
    return lo;
}
#endif
