/* Checks a weighted DFA (wmin output) against the shipped kal.dfa:
 * identical acceptance on random walks and junk, and prints word costs.
 *   usage: wcheck kal.wmin kal.dfa [word...]  */
#include "kaldfa.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>

static size_t nst; static long long narc; static int nsym; static char sym[256][16]; static int symlen[256];
static size_t *aoff; static unsigned char *asym, *aw; static int *atgt; static unsigned char *fin, *fw; static uint32_t d0;

static int wcost(const char *w){          /* -1 = rejected */
    int s = 0, c = (int)d0;
    while (*w) {
        int ok = 0;
        for (size_t k = aoff[s]; k < aoff[s+1]; k++) {
            int L = symlen[asym[k]];
            if (!strncmp(w, sym[asym[k]], L)) { c += aw[k]; s = atgt[k]; w += L; ok = 1; break; }
        }
        if (!ok) return -1;
    }
    return fin[s] ? c + fw[s] : -1;
}
static unsigned long long rs = 88172645463325252ULL;
static unsigned long long rnd(void){ rs^=rs<<13; rs^=rs>>7; rs^=rs<<17; return rs; }

int main(int argc, char **argv){
    FILE *f = fopen(argv[1], "rb");
    fread(&nst,8,1,f); fread(&narc,8,1,f); fread(&nsym,4,1,f);
    for (int i = 0; i < nsym; i++) { unsigned char L; fread(&L,1,1,f); fread(sym[i],L,1,f); sym[i][L]=0; symlen[i]=L; }
    aoff = malloc((nst+1)*sizeof(size_t)); asym = malloc(narc); aw = malloc(narc); atgt = malloc(narc*4);
    fin = malloc(nst); fw = malloc(nst);
    size_t p = 0; uint32_t t[3];
    for (size_t s = 0; s < nst; s++) { int len; fread(&len,4,1,f); fread(&fin[s],1,1,f); fread(&fw[s],1,1,f); aoff[s] = p;
        for (int k = 0; k < len; k++) { fread(t,4,3,f); asym[p]=t[0]; aw[p]=t[1]; atgt[p]=t[2]; p++; } }
    aoff[nst] = p; fread(&d0,4,1,f); fclose(f);

    int fd = open(argv[2], O_RDONLY); struct stat st; fstat(fd, &st);
    const uint8_t *buf = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    Kal k; kal_open(&k, buf, st.st_size);

    for (int i = 3; i < argc; i++) printf("%-24s cost %d   kal.dfa %s\n", argv[i], wcost(argv[i]), kal_accepts(&k, argv[i]) ? "accepts" : "rejects");
    if (argc > 3) return 0;

    long tested = 0, acc = 0, mism = 0; char w[256];
    for (int it = 0; it < 300000; it++) {            /* random walks in the weighted DFA */
        int s = 0, len = 0, steps = 1 + (int)(rnd() % 20);
        for (int i = 0; i < steps; i++) { size_t n = aoff[s+1]-aoff[s]; if (!n) break;
            size_t pk = aoff[s] + rnd() % n; int L = symlen[asym[pk]]; if (len + L > 250) break;
            memcpy(w+len, sym[asym[pk]], L); len += L; s = atgt[pk]; }
        w[len] = 0; if (!len) continue;
        int a = wcost(w) >= 0, b = kal_accepts(&k, w); tested++; acc += a;
        if (a != b) { if (mism < 5) printf("MISMATCH \"%s\" weighted=%d kal=%d\n", w, a, b); mism++; }
    }
    const char *alpha = "aeioulnstgrkpqvfjm-.bcdhwxyzNKI";
    for (int it = 0; it < 300000; it++) {             /* junk */
        int len = 1 + (int)(rnd() % 12);
        for (int i = 0; i < len; i++) w[i] = alpha[rnd() % 31]; w[len] = 0;
        int a = wcost(w) >= 0, b = kal_accepts(&k, w); tested++; acc += a;
        if (a != b) { if (mism < 5) printf("MISMATCH \"%s\" weighted=%d kal=%d\n", w, a, b); mism++; }
    }
    printf("tested %ld strings (%ld accepted), mismatches: %ld\n", tested, acc, mism);
    return mism ? 1 : 0;
}
