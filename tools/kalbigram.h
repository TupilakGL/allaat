/* KALBG: next-word bigrams, mmap-able beside kal.dfa / kal.frq.
     magic[8] "KALBG001"
     u32 nleft, u32 npairs, u32 reserved[2]
     u32 left_id[nleft]        word ids into kal.frq, sorted ascending
     u32 off[nleft+1]          pair ranges per left word
     pairs: (u32 right_id, u32 count)  count desc, then right word bytes asc
   Word ids reference the kal.frq table, so the bigram file is only valid
   against the exact kal.frq it was built with. */
#ifndef KALBIGRAM_H
#define KALBIGRAM_H
#include <stdint.h>
#include <string.h>

typedef struct {
    uint32_t nleft, npairs;
    const uint32_t *left, *off, *pairs;   /* pairs: 2*u32 each */
} Bg;

static int bg_open(Bg *b, const uint8_t *buf, size_t size){
    if (size < 24 || memcmp(buf,"KALBG001",8)) return -1;
    const uint32_t *h=(const uint32_t*)(buf+8);
    b->nleft=h[0]; b->npairs=h[1];
    b->left=(const uint32_t*)(buf+24);
    b->off=b->left+b->nleft;
    b->pairs=b->off+b->nleft+1;
    if ((const uint8_t*)(b->pairs + 2ull*b->npairs) > buf+size) return -1;
    return 0;
}
/* index into left[], or -1 */
static int bg_find(const Bg *b, uint32_t word_id){
    uint32_t lo=0, hi=b->nleft;
    while (lo<hi){ uint32_t m=lo+(hi-lo)/2;
        if (b->left[m]<word_id) lo=m+1; else hi=m; }
    return (lo<b->nleft && b->left[lo]==word_id) ? (int)lo : -1;
}
#endif
