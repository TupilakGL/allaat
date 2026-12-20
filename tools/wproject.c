/* Projects the weighted DFA (wmin) onto the shipped unweighted kal.dfa.
 * Every weighted state has exactly one unweighted image (same future
 * language), found by walking both machines in lockstep. Each kal.dfa arc
 * collects the weights its weighted preimages carry; we report how much they
 * disagree and emit one weight per arc (the minimum) plus a final weight.
 *   usage: wproject kal.wmin kal.dfa out.kalw  */
#include "kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>

int main(int argc, char **argv){
    FILE *f = fopen(argv[1], "rb"); size_t nst; long long narc; int nsym; char sym[256][16];
    fread(&nst,8,1,f); fread(&narc,8,1,f); fread(&nsym,4,1,f);
    for (int i = 0; i < nsym; i++) { unsigned char L; fread(&L,1,1,f); fread(sym[i],L,1,f); sym[i][L]=0; }
    size_t *aoff = malloc((nst+1)*sizeof(size_t)); unsigned char *asym = malloc(narc), *aw = malloc(narc);
    int *atgt = malloc(narc*4); unsigned char *fin = malloc(nst), *fw = malloc(nst);
    size_t p = 0; uint32_t t[3];
    for (size_t s = 0; s < nst; s++) { int len; fread(&len,4,1,f); fread(&fin[s],1,1,f); fread(&fw[s],1,1,f); aoff[s] = p;
        for (int k = 0; k < len; k++) { fread(t,4,3,f); asym[p]=t[0]; aw[p]=t[1] > 255 ? 255 : t[1]; atgt[p]=t[2]; p++; } }
    aoff[nst] = p; fclose(f);

    int fd = open(argv[2], O_RDONLY); struct stat st; fstat(fd, &st);
    const uint8_t *buf = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    Kal k; kal_open(&k, buf, st.st_size);
    for (int i = 0; i < nsym; i++)
        if (kal_symid(&k, sym[i], strlen(sym[i])) != i) { fprintf(stderr, "symbol order differs at %d (%s)\n", i, sym[i]); return 1; }

    /* global arc numbering for kal.dfa: state s owns arcs [ko[s], ko[s] + |labelset|) */
    size_t U = k.nstates; size_t *ko = malloc((U+1)*sizeof(size_t)); size_t ka = 0;
    for (size_t s = 0; s < U; s++) { KalState ks; kal_state(&k, s, &ks); ko[s] = ka; ka += ks.n; }
    ko[U] = ka;
    unsigned char *kmin = malloc(ka), *kmax = malloc(ka); memset(kmin, 255, ka); memset(kmax, 0, ka);
    unsigned char *fmin = malloc(U), *fmax = malloc(U); memset(fmin, 255, U); memset(fmax, 0, U);
    /* BFS over (weighted, unweighted) pairs: kal.dfa keeps arcs into its dead
       state, so states differing only in those were never merged and one
       weighted state can have several unweighted images. */
    size_t hm = (1u << 25) - 1; uint64_t *seen = calloc(hm + 1, 8);
    uint64_t *q = malloc((size_t)64 << 20); size_t qh = 0, qt = 0, qcap = (size_t)8 << 20;
    #define KEY(w,u) ((((uint64_t)(w) + 1) << 32) | (uint32_t)(u))
    #define VISIT(w,u) do { uint64_t kk = KEY(w,u); size_t i = (kk * 0x9e3779b97f4a7c15ULL) >> 39 & hm; \
        while (seen[i] && seen[i] != kk) i = (i + 1) & hm; \
        if (!seen[i]) { seen[i] = kk; if (qt == qcap) { qcap *= 2; q = realloc(q, qcap * 8); } q[qt++] = kk; } } while (0)
    uint32_t *pre = calloc(U, 4);
    VISIT(0, 0);
    while (qh < qt) {
        int w = (int)((q[qh] >> 32) - 1); int u = (int)(uint32_t)q[qh]; qh++; pre[u]++;
        KalState ks; kal_state(&k, u, &ks); const uint8_t *set = k.setptr[ks.setid] + 1;
        if (fin[w] != ks.final) { fprintf(stderr, "finality differs: w%d u%d\n", w, u); return 1; }
        if (fin[w]) { if (fw[w] < fmin[u]) fmin[u] = fw[w]; if (fw[w] > fmax[u]) fmax[u] = fw[w]; }
        size_t j = 0;
        for (size_t a = aoff[w]; a < aoff[w+1]; a++) {
            while (j < ks.n && set[j] != asym[a]) j++;
            if (j == ks.n) { fprintf(stderr, "arc missing in kal.dfa: w%d sym %s\n", w, sym[asym[a]]); return 1; }
            int ut = ks.tgt[kal_idx(&ks, j)];
            size_t g = ko[u] + j;
            if (aw[a] < kmin[g]) kmin[g] = aw[a]; if (aw[a] > kmax[g]) kmax[g] = aw[a];
            VISIT(atgt[a], ut);
        }
    }
    printf("%zu (weighted, unweighted) pairs\n", qt);
    size_t reached = 0, multi = 0, amb = 0, uncovered = 0, fam = 0; long spread[16] = {0};
    for (size_t u = 0; u < U; u++) { if (pre[u]) reached++; if (pre[u] > 1) multi++; if (fmax[u] > fmin[u] && fmin[u] != 255) fam++; }
    for (size_t g = 0; g < ka; g++) { if (kmin[g] == 255) { uncovered++; continue; }
        int d = kmax[g] - kmin[g]; spread[d < 15 ? d : 15]++; if (d) amb++; }
    printf("weighted %zu states -> kal.dfa %zu states (%zu reached, %zu with >1 preimage)\n", nst, U, reached, multi);
    printf("kal.dfa arcs %zu: %zu uncovered, %zu with conflicting weights (%.1f%%)\n", ka, uncovered, amb, 100.0*amb/ka);
    printf("weight spread per arc:"); for (int i = 0; i < 16; i++) if (spread[i]) printf(" %d:%ld", i, spread[i]); printf("\n");
    printf("final weights conflicting on %zu states\n", fam);
    if (argc > 3) {
        FILE *o = fopen(argv[3], "wb"); fwrite("KALW0001", 8, 1, o);
        uint64_t hdr[2] = { U, ka }; fwrite(hdr, 8, 2, o);
        for (size_t g = 0; g < ka; g++) if (kmin[g] == 255) kmin[g] = 0;
        for (size_t u = 0; u < U; u++) if (fmin[u] == 255) fmin[u] = 0;
        fwrite(ko, sizeof(size_t), U+1, o); fwrite(kmin, 1, ka, o); fwrite(fmin, 1, U, o); fclose(o);
    }
    return 0;
}
