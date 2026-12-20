/* Evaluates completion ranking against the analyser's true morphological cost.
 *   weval gen  kal.dfa kal.wmin kal.kalw N           -> prefixes + candidate words (stdout)
 *   weval eval kal.dfa kal.wmin kal.kalw cand.txt costs.tsv
 * Methods: A shortest-first (shipped), B full weighted DFA, C kal.dfa + projected weights. */
#include "kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>

#define EXTRA 7
static Kal K; static const uint8_t *W8; static const size_t *KO; static const uint8_t *KW, *KF;
/* weighted DFA */
static size_t wn; static int wsym; static char sym[256][16]; static int symlen[256];
static size_t *aoff; static unsigned char *asym, *aw; static int *atgt; static unsigned char *fin, *fw;

static void *mapf(const char *p, size_t *sz){ int fd = open(p, O_RDONLY); struct stat st; fstat(fd, &st); *sz = st.st_size;
    return mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0); }
static void loadw(const char *p){
    FILE *f = fopen(p, "rb"); long long na; fread(&wn,8,1,f); fread(&na,8,1,f); fread(&wsym,4,1,f);
    for (int i = 0; i < wsym; i++) { unsigned char L; fread(&L,1,1,f); fread(sym[i],L,1,f); sym[i][L]=0; symlen[i]=L; }
    aoff = malloc((wn+1)*sizeof(size_t)); asym = malloc(na); aw = malloc(na); atgt = malloc(na*4); fin = malloc(wn); fw = malloc(wn);
    size_t p2 = 0; uint32_t t[3];
    for (size_t s = 0; s < wn; s++) { int len; fread(&len,4,1,f); fread(&fin[s],1,1,f); fread(&fw[s],1,1,f); aoff[s] = p2;
        for (int k = 0; k < len; k++) { fread(t,4,3,f); asym[p2]=t[0]; aw[p2]=t[1]>255?255:t[1]; atgt[p2]=t[2]; p2++; } }
    aoff[wn] = p2; fclose(f);
}
static void loadp(const char *p){ size_t sz; const uint8_t *b = mapf(p, &sz); uint64_t U = ((const uint64_t*)(b+8))[0], A = ((const uint64_t*)(b+8))[1];
    KO = (const size_t*)(b+24); KW = b + 24 + (U+1)*sizeof(size_t); KF = KW + A; }

static int clen(unsigned char c){ return c>=0xF0?4:c>=0xE0?3:c>=0xC0?2:1; }

/* ---- generic best-first over (cost, len, bytes); heap of nodes ---- */
typedef struct { int cost, len; uint32_t st; char s[40]; } Node;
static Node *hp; static int hn;
static int less(const Node *a, const Node *b){ if (a->cost != b->cost) return a->cost < b->cost; if (a->len != b->len) return a->len < b->len; return strcmp(a->s, b->s) < 0; }
static void hpush(Node x){ int i = hn++; hp[i] = x; while (i) { int p = (i-1)/2; if (!less(&hp[i], &hp[p])) break; Node t = hp[p]; hp[p] = hp[i]; hp[i] = t; i = p; } }
static Node hpop(void){ Node r = hp[0]; hp[0] = hp[--hn]; int i = 0; for (;;) { int l = 2*i+1, m = i;
    if (l < hn && less(&hp[l], &hp[m])) m = l; if (l+1 < hn && less(&hp[l+1], &hp[m])) m = l+1; if (m == i) break; Node t = hp[m]; hp[m] = hp[i]; hp[i] = t; i = m; } return r; }

/* A: shipped shortest-first */
static int methodA(const char *pre, char out[][40], int want){
    static char o[64][96]; static KalQN q[200000];
    int n = kal_complete(&K, pre, o, want, EXTRA, q, 200000); if (n < 0) n = 0;
    for (int i = 0; i < n; i++) snprintf(out[i], 40, "%s", o[i] + strlen(pre));
    return n;
}
/* B: weighted DFA, exact best-first. A final node is emitted with its final weight
   added, so it is pushed back with cost+fw and flagged by st = UINT32_MAX. */
static int methodB(const char *pre, char out[][40], int want){
    int s = 0;
    for (const char *p = pre; *p; ) { int L = clen(*p), ok = 0;
        for (size_t a = aoff[s]; a < aoff[s+1]; a++) if (symlen[asym[a]] == L && !memcmp(sym[asym[a]], p, L)) { s = atgt[a]; ok = 1; break; }
        if (!ok) return 0; p += L; }
    hn = 0; Node r = {0, 0, (uint32_t)s, ""}; hpush(r); int n = 0, pops = 0;
    while (hn && n < want && pops++ < 200000) {
        Node x = hpop();
        if (x.st == UINT32_MAX) { if (x.len) snprintf(out[n++], 40, "%s", x.s); continue; }
        if (fin[x.st]) { Node f = x; f.cost += fw[x.st]; f.st = UINT32_MAX; hpush(f); }
        for (size_t a = aoff[x.st]; a < aoff[x.st+1]; a++) { int L = symlen[asym[a]]; if (x.len + L > EXTRA) continue;
            Node y = x; y.cost += aw[a]; memcpy(y.s + x.len, sym[asym[a]], L); y.len += L; y.s[y.len] = 0; y.st = atgt[a]; hpush(y); }
    }
    return n;
}
/* C: kal.dfa + projected weights, pruned by the dist table */
static int methodC(const char *pre, char out[][40], int want){
    int32_t s = 0;
    for (const char *p = pre; *p; ) { int L = clen(*p); s = kal_step(&K, s, p, L); if (s < 0) return 0; p += L; }
    hn = 0; Node r = {0, 0, (uint32_t)s, ""}; hpush(r); int n = 0, pops = 0;
    while (hn && n < want && pops++ < 200000) {
        Node x = hpop();
        if (x.st == UINT32_MAX) { if (x.len) snprintf(out[n++], 40, "%s", x.s); continue; }
        KalState ks; kal_state(&K, x.st, &ks);
        if (ks.final) { Node f = x; f.cost += KF[x.st]; f.st = UINT32_MAX; hpush(f); }
        const uint8_t *set = K.setptr[ks.setid] + 1;
        for (uint32_t j = 0; j < ks.n; j++) { int sid = set[j], L = K.symlen[sid]; uint32_t t = ks.tgt[kal_idx(&ks, j)];
            uint8_t dd = K.dist[t]; if (dd == 255 || x.len + L + dd > EXTRA) continue;
            Node y = x; y.cost += KW[KO[x.st] + j]; memcpy(y.s + x.len, K.symptr[sid], L); y.len += L; y.s[y.len] = 0; y.st = t; hpush(y); }
    }
    return n;
}

static long missing[3];
static unsigned long long rs = 0x9E3779B97F4A7C15ULL;
static unsigned long long rnd(void){ rs^=rs<<13; rs^=rs>>7; rs^=rs<<17; return rs; }

int main(int argc, char **argv){
    size_t sz; const uint8_t *b = mapf(argv[2], &sz); kal_open(&K, b, sz);
    loadw(argv[3]); loadp(argv[4]);
    hp = malloc(sizeof(Node) * 400000);
    if (!strcmp(argv[1], "gen")) {
        int N = atoi(argv[5]); int made = 0; char inl[128];
        if (N == 0) while (fgets(inl, sizeof inl, stdin)) {      /* prefixes from stdin */
            inl[strcspn(inl, "\n")] = 0; if (!*inl) continue;
            printf("P\t%s\n", inl);
            static char o2[3000][96]; static KalQN q2[400000];
            int n = kal_complete(&K, inl, o2, 3000, EXTRA, q2, 400000);
            for (int i = 0; i < n; i++) printf("W\t%s\n", o2[i]);
            char r[8][40]; int m;
            m = methodB(inl, r, 3); for (int i = 0; i < m; i++) printf("W\t%s%s\n", inl, r[i]);
            m = methodC(inl, r, 3); for (int i = 0; i < m; i++) printf("W\t%s%s\n", inl, r[i]);
        }
        while (made < N) {
            /* random cheap word: walk the weighted DFA preferring zero-weight arcs */
            char w[64]; int len = 0, s = 0, cost = 0;
            for (int step = 0; step < 16; step++) {
                size_t lo = aoff[s], hi = aoff[s+1]; if (lo == hi) break;
                size_t pick = lo + rnd() % (hi - lo);
                for (int tries = 0; tries < 8 && aw[pick] > 0; tries++) pick = lo + rnd() % (hi - lo);
                int L = symlen[asym[pick]]; if (len + L > 30) break;
                if (!(asym[pick] < wsym && (sym[asym[pick]][0] >= 'a' && sym[asym[pick]][0] <= 'z'))) break;
                memcpy(w + len, sym[asym[pick]], L); len += L; cost += aw[pick]; s = atgt[pick];
                if (fin[s] && len >= 6 && rnd() % 3 == 0) break;
            }
            if (!fin[s] || len < 6 || cost > 3) continue;
            int plen = 3 + (int)(rnd() % (len - 4)); w[plen] = 0;
            printf("P\t%s\n", w);
            static char o[3000][96]; static KalQN q[400000];
            int n = kal_complete(&K, w, o, 3000, EXTRA, q, 400000);
            for (int i = 0; i < n; i++) printf("W\t%s\n", o[i]);
            char r[8][40]; int m;
            m = methodB(w, r, 3); for (int i = 0; i < m; i++) printf("W\t%s%s\n", w, r[i]);
            m = methodC(w, r, 3); for (int i = 0; i < m; i++) printf("W\t%s%s\n", w, r[i]);
            made++;
        }
        return 0;
    }
    /* eval */
    FILE *cf = fopen(argv[6], "r"); size_t cap = 1 << 22, nc = 0;
    char **cw = malloc(cap * sizeof(char*)); int *cc = malloc(cap * 4); char line[512];
    while (fgets(line, sizeof line, cf)) { char *t = strchr(line, '\t'); if (!t) continue; *t = 0;
        cw[nc] = strdup(line); cc[nc] = atoi(t + 1); nc++; }
    fclose(cf);
    /* hash lookup */
    size_t hm = 1; while (hm < nc * 2) hm <<= 1; hm--; long *ht = malloc((hm+1) * sizeof(long)); memset(ht, -1, (hm+1)*sizeof(long));
    #define H(s) ({ uint64_t h = 1469598103934665603ULL; for (const char *z = (s); *z; z++) { h ^= (unsigned char)*z; h *= 1099511628211ULL; } h; })
    for (size_t i = 0; i < nc; i++) { size_t j = H(cw[i]) & hm; while (ht[j] >= 0 && strcmp(cw[ht[j]], cw[i])) j = (j+1) & hm; ht[j] = i; }
    #define COST(s) ({ size_t j = H(s) & hm; int c = 99; while (ht[j] >= 0) { if (!strcmp(cw[ht[j]], (s))) { c = cc[ht[j]]; break; } j = (j+1) & hm; } c; })

    FILE *pf = fopen(argv[5], "r"); int np = 0; double reg[3] = {0}; int top1[3] = {0}; int shown = 0;
    char pre[128]; char **cands = malloc(sizeof(char*) * 10000); int ncand = 0;
    int more = fgets(line, sizeof line, pf) != NULL;
    while (more) {
        line[strcspn(line, "\n")] = 0; snprintf(pre, sizeof pre, "%s", line + 2); ncand = 0;
        while ((more = fgets(line, sizeof line, pf) != NULL) && line[0] == 'W') { line[strcspn(line, "\n")] = 0; if (ncand < 10000) cands[ncand++] = strdup(line + 2); }
        /* oracle: best 3 by (true cost, length, bytes), excluding the prefix itself */
        int best[3] = {99, 99, 99}; char bw[3][96] = {"", "", ""};
        for (int i = 0; i < ncand; i++) { if (!strcmp(cands[i], pre)) continue; int c = COST(cands[i]); int L = strlen(cands[i]);
            for (int k = 0; k < 3; k++) { int bl = strlen(bw[k]);
                if (c < best[k] || (c == best[k] && (L < bl || (L == bl && strcmp(cands[i], bw[k]) < 0)))) {
                    if (k < 2 && !strcmp(bw[k], cands[i])) break;
                    for (int z = 2; z > k; z--) { best[z] = best[z-1]; strcpy(bw[z], bw[z-1]); }
                    best[k] = c; strcpy(bw[k], cands[i]); break; }
                if (!strcmp(bw[k], cands[i])) break; } }
        for (int i = 0; i < ncand; i++) free(cands[i]);
        if (best[0] == 99) continue;
        int opt = best[0] + (best[1] < 99 ? best[1] : 0) + (best[2] < 99 ? best[2] : 0);
        char r[3][8][40]; int m[3];
        m[0] = methodA(pre, r[0], 3); m[1] = methodB(pre, r[1], 3); m[2] = methodC(pre, r[2], 3);
        int got[3][3];
        for (int k = 0; k < 3; k++) { int sum = 0; for (int i = 0; i < 3; i++) { char full[96]; int c = 99;
                if (i < m[k]) { snprintf(full, 96, "%s%s", pre, r[k][i]); c = COST(full); }
                if (i < m[k] && c == 99) { missing[k]++; if (getenv("MISS")) printf("MISS\t%s%s\n", pre, r[k][i]); }
                got[k][i] = c; if (i < 3 && best[i] < 99) sum += (c == 99 ? 12 : c); }
            reg[k] += sum - opt; if (got[k][0] == best[0]) top1[k]++; }
        np++;
        if (shown < 14 && !getenv("MISS")) { shown++;
            printf("%-12s oracle:", pre); for (int i = 0; i < 3; i++) if (best[i] < 99) printf(" %s(%d)", bw[i], best[i]); printf("\n");
            const char *nm = "ABC";
            for (int k = 0; k < 3; k++) { printf("   %c:", nm[k]); for (int i = 0; i < m[k]; i++) printf(" %s%s(%d)", pre, r[k][i], got[k][i]); printf("\n"); } }
    }
    printf("\n%d prefixes\n", np);
    const char *names[3] = {"A shortest-first (shipped)", "B full weighted DFA", "C kal.dfa + projected"};
    for (int k = 0; k < 3; k++) printf("%-28s top-1 optimal %5.1f%%   mean excess cost of top-3 %.2f   (uncosted %ld)\n", names[k], 100.0*top1[k]/np, reg[k]/np, missing[k]);
    return 0;
}
