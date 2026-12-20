/* Factored-representation sizing: minimise the weighted DFA with weights
   ignored (= the trimmed minimal unweighted DFA U), then describe every
   weighted state as (u, copy index). Reports the cost of storing arcs as
   copy indices rather than full targets. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
int main(int argc, char **argv){
    FILE *f = fopen(argv[1], "rb"); size_t n; long long na; int ns; fread(&n,8,1,f); fread(&na,8,1,f); fread(&ns,4,1,f);
    for (int i = 0; i < ns; i++) { unsigned char L; char b[32]; fread(&L,1,1,f); fread(b,L,1,f); }
    size_t *aoff = malloc((n+1)*sizeof(size_t)); unsigned char *asym = malloc(na), *aw = malloc(na), *fin = malloc(n), *fw = malloc(n); int *atgt = malloc(na*4);
    size_t p = 0; uint32_t t[3];
    for (size_t s = 0; s < n; s++) { int len; fread(&len,4,1,f); fread(&fin[s],1,1,f); fread(&fw[s],1,1,f); aoff[s] = p;
        for (int k = 0; k < len; k++) { fread(t,4,3,f); asym[p]=t[0]; aw[p]=t[1]; atgt[p]=t[2]; p++; } }
    aoff[n] = p; fclose(f);
    int *blk = malloc(n*4), *nb = malloc(n*4); for (size_t s = 0; s < n; s++) blk[s] = fin[s];
    size_t hc = 1; while (hc < n*2) hc <<= 1; size_t hm = hc-1; uint64_t *hk = malloc(hc*8); int *hv = malloc(hc*4); size_t nbk = 2;
    for (int it = 0; it < 400; it++) { memset(hk, 0, hc*8); size_t nn = 0;
        for (size_t s = 0; s < n; s++) { uint64_t h = 1469598103934665603ULL; h ^= blk[s]+1; h *= 1099511628211ULL;
            for (size_t a = aoff[s]; a < aoff[s+1]; a++) { h ^= asym[a]+0x9e37; h *= 1099511628211ULL; h ^= blk[atgt[a]]+1; h *= 1099511628211ULL; }
            h |= 1; size_t i = h & hm; while (hk[i] && hk[i] != h) i = (i+1) & hm; if (!hk[i]) { hk[i] = h; hv[i] = nn++; } nb[s] = hv[i]; }
        memcpy(blk, nb, n*4); if (nn == nbk) break; nbk = nn; }
    int *m = calloc(nbk, 4); for (size_t s = 0; s < n; s++) m[blk[s]]++;
    long uarcs = 0; int *seen = calloc(nbk, 4);
    for (size_t s = 0; s < n; s++) if (!seen[blk[s]]) { seen[blk[s]] = 1; uarcs += aoff[s+1]-aoff[s]; }
    long hist[10] = {0}; int mx = 0; for (size_t u = 0; u < nbk; u++) { int b = 0; while ((1 << b) < m[u]) b++; hist[b < 9 ? b : 9]++; if (m[u] > mx) mx = m[u]; }
    double taubits = 0; for (size_t s = 0; s < n; s++) for (size_t a = aoff[s]; a < aoff[s+1]; a++) { int b = 0; while ((1 << b) < m[blk[atgt[a]]]) b++; taubits += b; }
    printf("weighted %zu states / %lld arcs  ->  unweighted U %zu states / %ld arcs\n", n, na, nbk, uarcs);
    printf("copies per U state: max %d; bits needed:", mx); for (int b = 0; b < 10; b++) if (hist[b]) printf(" %db:%ld", b, hist[b]); printf("\n");
    printf("copy-index bits over all weighted arcs: %.2f MB (%.2f bits/arc)\n", taubits/8/1048576, taubits/na);
    return 0;
}
