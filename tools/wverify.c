/* Verifies a packed KALDFA03 against the unpacked weighted DFA it came from:
   identical acceptance, identical prefix costs, identical ranked completions.
     wverify kal.wmin kal.w.dfa prefixes.txt */
#include "kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
static size_t wn; static int wsym; static char sym[256][16]; static int symlen[256];
static size_t *aoff; static unsigned char *asym, *aw, *fin, *fw; static int *atgt;
static int clen(unsigned char c){ return c>=0xF0?4:c>=0xE0?3:c>=0xC0?2:1; }
static int wwalk(const char *w, int *cost){ int s = 0, c = 0;
    for (const char *p = w; *p; ) { int L = clen(*p), ok = 0;
        for (size_t a = aoff[s]; a < aoff[s+1]; a++) if (symlen[asym[a]] == L && !memcmp(sym[asym[a]], p, L)) { c += aw[a]; s = atgt[a]; ok = 1; break; }
        if (!ok) return -1; p += L; }
    *cost = c; return s; }
typedef struct { int cost, len; int st; char s[40]; } N;
static N *hp; static int hn;
static int lt(const N *a, const N *b){ if (a->cost != b->cost) return a->cost < b->cost; if (a->len != b->len) return a->len < b->len; return strcmp(a->s, b->s) < 0; }
static void push(N x){ int i = hn++; hp[i] = x; while (i) { int p = (i-1)/2; if (!lt(&hp[i], &hp[p])) break; N t = hp[p]; hp[p] = hp[i]; hp[i] = t; i = p; } }
static N pop(void){ N r = hp[0]; hp[0] = hp[--hn]; int i = 0; for (;;) { int l = 2*i+1, m = i;
    if (l < hn && lt(&hp[l], &hp[m])) m = l; if (l+1 < hn && lt(&hp[l+1], &hp[m])) m = l+1; if (m == i) break; N t = hp[m]; hp[m] = hp[i]; hp[i] = t; i = m; } return r; }
static int ref(int s, char out[][40], int *costs, int want, int extra){
    hn = 0; N r = {0, 0, s, ""}; push(r); int n = 0;
    while (hn && n < want) { N x = pop();
        if (x.st < 0) { snprintf(out[n], 40, "%s", x.s); costs[n++] = x.cost; continue; }
        if (fin[x.st] && x.len) { N f = x; f.cost += fw[x.st]; f.st = -1; push(f); }
        for (size_t a = aoff[x.st]; a < aoff[x.st+1]; a++) { int L = symlen[asym[a]]; if (x.len + L > extra) continue;
            N y = x; y.cost += aw[a]; memcpy(y.s + x.len, sym[asym[a]], L); y.len += L; y.s[y.len] = 0; y.st = atgt[a]; push(y); } }
    return n; }
static unsigned long long rs = 88172645463325252ULL;
static unsigned long long rnd(void){ rs^=rs<<13; rs^=rs>>7; rs^=rs<<17; return rs; }
int main(int argc, char **argv){
    FILE *f = fopen(argv[1], "rb"); long long na; fread(&wn,8,1,f); fread(&na,8,1,f); fread(&wsym,4,1,f);
    for (int i = 0; i < wsym; i++) { unsigned char L; fread(&L,1,1,f); fread(sym[i],L,1,f); sym[i][L]=0; symlen[i]=L; }
    aoff = malloc((wn+1)*sizeof(size_t)); asym = malloc(na); aw = malloc(na); atgt = malloc(na*4); fin = malloc(wn); fw = malloc(wn);
    size_t p = 0; uint32_t t[3];
    for (size_t s = 0; s < wn; s++) { int len; fread(&len,4,1,f); fread(&fin[s],1,1,f); fread(&fw[s],1,1,f); aoff[s] = p;
        for (int k = 0; k < len; k++) { fread(t,4,3,f); asym[p]=t[0]; aw[p]=t[1]; atgt[p]=t[2]; p++; } }
    aoff[wn] = p; fclose(f);
    int fd = open(argv[2], O_RDONLY); struct stat st; fstat(fd, &st);
    const uint8_t *buf = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    Kal k; if (kal_open(&k, buf, st.st_size)) { printf("bad dfa\n"); return 1; }
    kal_rank_w = 0;    /* this checks the packing against a cost-ordered reference, not the ranking policy */
    hp = malloc(sizeof(N) * 2000000);
    static KalWN heap[KAL_WCAP + 64];
    long bad = 0, tested = 0; char w[256];
    for (int it = 0; it < 300000; it++) {
        int s = 0, len = 0, steps = 1 + (int)(rnd() % 20);
        for (int i = 0; i < steps; i++) { size_t n = aoff[s+1]-aoff[s]; if (!n) break;
            size_t pk = aoff[s] + rnd() % n; int L = symlen[asym[pk]]; if (len + L > 250) break;
            memcpy(w+len, sym[asym[pk]], L); len += L; s = atgt[pk]; }
        w[len] = 0; if (!len) continue;
        if (it & 1) { w[rnd() % len] = "aeiqkx"[rnd() % 6]; }
        int c1, s1 = wwalk(w, &c1); uint32_t u, c; int c2; int r2 = kal_wwalk(&k, w, &u, &c, &c2);
        int a1 = s1 >= 0 && fin[s1], a2 = kal_accepts(&k, w);
        tested++;
        if (a1 != a2 || (s1 >= 0) != (r2 == 0) || (s1 >= 0 && c1 != c2)) { if (bad < 5) printf("MISMATCH %s: acc %d/%d walk %d/%d cost %d/%d\n", w, a1, a2, s1 >= 0, r2 == 0, c1, c2); bad++; }
    }
    printf("acceptance + prefix cost: %ld strings, %ld mismatches\n", tested, bad);
    FILE *pf = fopen(argv[3], "r"); char line[256]; long np = 0, cbad = 0;
    while (fgets(line, sizeof line, pf)) {
        if (line[0] != 'P') continue; line[strcspn(line, "\n")] = 0; const char *pre = line + 2;
        int cp, s = wwalk(pre, &cp); if (s < 0) continue;
        char o1[8][40]; int k1[8]; int n1 = ref(s, o1, k1, 8, 7);
        uint32_t u, c; int cc; kal_wwalk(&k, pre, &u, &c, &cc);
        char o2[8][96]; int k2[8]; int n2 = kal_wcomplete(&k, u, c, pre, o2, k2, 8, 7, heap);
        int same = n1 == n2; for (int i = 0; same && i < n1; i++) { char full[96]; snprintf(full, 96, "%s%s", pre, o1[i]); same = !strcmp(full, o2[i]) && k1[i] == k2[i]; }
        np++; if (!same) { if (cbad < 5) { printf("COMPLETION MISMATCH %s:", pre); for (int i = 0; i < n1; i++) printf(" %s%s(%d)", pre, o1[i], k1[i]); printf(" |"); for (int i = 0; i < n2; i++) printf(" %s(%d)", o2[i], k2[i]); printf("\n"); } cbad++; }
    }
    printf("ranked completion: %ld prefixes, %ld mismatches\n", np, cbad);
    return bad || cbad;
}
