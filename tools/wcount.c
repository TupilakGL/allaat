/* Counts words in the weighted DFA by cost (≤ budget, ≤ maxlen bytes). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
static size_t *aoff; static unsigned char *asym, *aw, *fin, *fw; static int *atgt; static int symlen[256];
static long cnt[8]; static long bytes[8]; static int B, ML;
static void dfs(int s, int c, int len){
    if (fin[s] && c + fw[s] <= B) { cnt[c + fw[s]]++; bytes[c + fw[s]] += len; }
    for (size_t a = aoff[s]; a < aoff[s+1]; a++) { int nc = c + aw[a], nl = len + symlen[asym[a]];
        if (nc <= B && nl <= ML) dfs(atgt[a], nc, nl); }
}
int main(int argc, char **argv){
    B = atoi(argv[2]); ML = atoi(argv[3]);
    FILE *f = fopen(argv[1], "rb"); size_t n; long long na; int ns; fread(&n,8,1,f); fread(&na,8,1,f); fread(&ns,4,1,f);
    for (int i = 0; i < ns; i++) { unsigned char L; char b[32]; fread(&L,1,1,f); fread(b,L,1,f); symlen[i] = L; }
    aoff = malloc((n+1)*sizeof(size_t)); asym = malloc(na); aw = malloc(na); atgt = malloc(na*4); fin = malloc(n); fw = malloc(n);
    size_t p = 0; uint32_t t[3];
    for (size_t s = 0; s < n; s++) { int len; fread(&len,4,1,f); fread(&fin[s],1,1,f); fread(&fw[s],1,1,f); aoff[s] = p;
        for (int k = 0; k < len; k++) { fread(t,4,3,f); asym[p]=t[0]; aw[p]=t[1]; atgt[p]=t[2]; p++; } }
    aoff[n] = p; fclose(f);
    dfs(0, 0, 0);
    long tot = 0, tb = 0;
    for (int c = 0; c <= B; c++) { tot += cnt[c]; tb += bytes[c]; printf("cost %d: %ld words (cumulative %ld, %.1f MB of text)\n", c, cnt[c], tot, tb/1048576.0); }
    return 0;
}
