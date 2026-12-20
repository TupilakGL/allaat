/* Weighted determinization of the surface side of kal.foma.
 *
 * Like det.c, but every arc carries the morphological cost of its analysis
 * symbol (morphcost.h), and the result is a deterministic *weighted*
 * automaton over the tropical semiring: a word's weight is the cost of its
 * cheapest analysis. Tags mostly sit on epsilon (surface-silent) arcs, so the
 * epsilon closure is a shortest-path computation.
 *
 * A DFA state is a set of (nfa_state, residual) pairs: the residual is the
 * extra cost of reaching that NFA state over the cheapest member. Residuals
 * are clamped at CAP. Clamping only coarsens costs between near-duplicate
 * analyses; it never adds or removes a path, so the accepted language is
 * exactly that of the unweighted automaton — and it guarantees termination.
 *
 *   usage: wdet kal.net out.wraw [cap]
 * out: u64 nstates, u64 narcs, u32 nsym, symbols (u8 len + bytes),
 *      per state: u32 narcs, u8 final, u8 finalWeight, narcs * (u32 sym, u32 w, u32 target)
 */
#include "fomanet.h"
#include "morphcost.h"
#include <stdint.h>
#include <time.h>

static unsigned CAP = 12;   /* residual clamp; argv[3], at most 15 */
#define CAPMAX 15u
#define PACK(q,w) (((uint32_t)(q) << 4) | (uint32_t)(w))
#define QOF(x) ((x) >> 4)
#define WOF(x) ((x) & 15u)

static Net *n; static int N;
static int *es, *et; static unsigned char *ew;             /* epsilon arcs */
static int *ls, *lt; static unsigned char *lsym, *lw;      /* labelled arcs (dense sym) */
static int nsym; static char *symname[256]; static int dense_of[8192];

/* Closure distances are exact up to DMAX; only the *residual* stored in a
 * subset is clamped to CAP. Arc weights (the min over the subset) are never
 * clamped — clamping those would flatten every word's cost to CAP. */
#define DMAX 254u
static unsigned char *dist; static int *touched; static int ntouched;
static int *bucket[DMAX+1]; static int bcount[DMAX+1], bcap[DMAX+1];
static unsigned maxb;

static void bpush(unsigned b, int q){
    if (bcount[b] == bcap[b]) { bcap[b] = bcap[b] ? bcap[b] * 2 : 256; bucket[b] = realloc(bucket[b], (size_t)bcap[b] * 4); }
    bucket[b][bcount[b]++] = q;
    if (b > maxb) maxb = b;
}
static void closure(void){
    for (unsigned b = 0; b <= maxb; b++) {
        for (int i = 0; i < bcount[b]; i++) {       /* bcount may grow while iterating */
            int q = bucket[b][i];
            if (dist[q] != b) continue;
            for (int k = es[q]; k < es[q+1]; k++) {
                int t = et[k]; unsigned nd = b + ew[k]; if (nd > DMAX) nd = DMAX;
                if (nd < dist[t]) {
                    if (dist[t] == 255) touched[ntouched++] = t;
                    dist[t] = (unsigned char)nd;
                    bpush(nd, t);
                }
            }
        }
    }
}
static void reset(void){
    for (int i = 0; i < ntouched; i++) dist[touched[i]] = 255;
    ntouched = 0;
    for (unsigned b = 0; b <= maxb; b++) bcount[b] = 0;
    maxb = 0;
}
static void seed(int q, unsigned w){
    if (w > DMAX) w = DMAX;
    if (w < dist[q]) {
        if (dist[q] == 255) touched[ntouched++] = q;
        dist[q] = (unsigned char)w;
        bpush(w, q);
    }
}
static int cmpu(const void *a, const void *b){ uint32_t x=*(const uint32_t*)a, y=*(const uint32_t*)b; return x<y?-1:x>y; }

/* collect touched states into set (normalised); returns arc weight (min) */
static unsigned harvest(uint32_t *set, int *cnt){
    unsigned m = 255;
    for (int i = 0; i < ntouched; i++) if (dist[touched[i]] < m) m = dist[touched[i]];
    int c = 0;
    for (int i = 0; i < ntouched; i++) { int q = touched[i]; unsigned r = dist[q] - m; set[c++] = PACK(q, r > CAP ? CAP : r); }
    qsort(set, c, 4, cmpu);
    *cnt = c;
    return m;
}

/* ---- subset store ----
 * Subsets are identified by a 128-bit fingerprint, so only the *pending*
 * ones need keeping: states are processed in id order, so the pending
 * subsets are a contiguous tail of the arena, compacted as it drains.
 * Memory therefore tracks the BFS frontier, not the whole automaton.
 * (Collision odds at 10^7 states: ~10^-25.) */
static uint32_t *arena; static size_t arena_n, arena_cap, arena_base;   /* absolute offsets */
static uint64_t *hk1, *hk2; static int *hval; static size_t hmask;
static size_t *soff; static int *slen; static unsigned char *sfin, *sfw; static size_t ns, scap;

static void fp(const uint32_t *s, int c, uint64_t *a, uint64_t *b){
    uint64_t h1 = 1469598103934665603ULL ^ (uint64_t)c, h2 = 0x9e3779b97f4a7c15ULL + (uint64_t)c * 0xff51afd7ed558ccdULL;
    for (int i = 0; i < c; i++) {
        h1 ^= s[i]; h1 *= 1099511628211ULL;
        h2 += s[i]; h2 ^= h2 >> 29; h2 *= 0xbf58476d1ce4e5b9ULL; h2 ^= h2 >> 32;
    }
    *a = h1 | 1; *b = h2;
}
static void grow_hash(void){
    size_t ncap = (hmask + 1) * 2, nm = ncap - 1;
    uint64_t *n1 = calloc(ncap, 8), *n2 = malloc(ncap * 8); int *nv = malloc(ncap * 4);
    if (!n1 || !n2 || !nv) { fprintf(stderr, "hash OOM\n"); exit(2); }
    for (size_t i = 0; i <= hmask; i++) if (hk1[i]) {
        size_t j = (hk1[i] ^ hk2[i]) & nm; while (n1[j]) j = (j + 1) & nm;
        n1[j] = hk1[i]; n2[j] = hk2[i]; nv[j] = hval[i];
    }
    free(hk1); free(hk2); free(hval); hk1 = n1; hk2 = n2; hval = nv; hmask = nm;
}
static const uint32_t *subset(size_t d){ return arena + (soff[d] - arena_base); }
static void compact(size_t done){
    size_t keep_from = done < ns ? soff[done] : arena_base + arena_n;
    size_t drop = keep_from - arena_base;
    if (drop < arena_n / 2 || drop < (1u << 20)) return;
    memmove(arena, arena + drop, (arena_n - drop) * 4);
    arena_n -= drop; arena_base += drop;
}
static int intern(const uint32_t *set, int c){
    uint64_t a, b; fp(set, c, &a, &b);
    size_t i = (a ^ b) & hmask;
    while (hk1[i]) { if (hk1[i] == a && hk2[i] == b) return hval[i]; i = (i + 1) & hmask; }
    if (arena_n + c > arena_cap) { while (arena_n + c > arena_cap) arena_cap *= 2;
        arena = realloc(arena, arena_cap * 4); if (!arena) { fprintf(stderr, "arena OOM\n"); exit(2); } }
    if (ns >= scap) { scap *= 2;
        soff = realloc(soff, scap * sizeof(size_t)); slen = realloc(slen, scap * 4);
        sfin = realloc(sfin, scap); sfw = realloc(sfw, scap); }
    int d = (int)ns++;
    soff[d] = arena_base + arena_n; slen[d] = c; memcpy(arena + arena_n, set, (size_t)c * 4); arena_n += c;
    unsigned fw = 255;
    for (int k = 0; k < c; k++) if (n->final[QOF(set[k])] && WOF(set[k]) < fw) fw = WOF(set[k]);
    sfin[d] = fw != 255; sfw[d] = fw == 255 ? 0 : (unsigned char)fw;
    hk1[i] = a; hk2[i] = b; hval[i] = d;
    if (ns * 2 > hmask) grow_hash();
    return d;
}

int main(int argc, char **argv){
    if (argc < 3) { fprintf(stderr, "usage: wdet kal.net out.wraw [cap]\n"); return 2; }
    if (argc > 3) { CAP = (unsigned)atoi(argv[3]); if (CAP > CAPMAX) CAP = CAPMAX; }
    n = net_read(argv[1]); N = n->nstates;
    int at = -1; for (int i = 0; i < n->nsigma; i++) if (n->sigma[i] && !strcmp(n->sigma[i], "@")) at = i;
    unsigned char *cost = malloc(n->nsigma);
    for (int i = 0; i < n->nsigma; i++) { int c = morph_cost(n->sigma[i]); cost[i] = c > 15 ? 15 : c; }

    memset(dense_of, -1, sizeof dense_of); nsym = 0;
    for (int s = 0; s < N; s++) for (int i = n->arc_start[s]; i < n->arc_start[s+1]; i++) {
        int o = n->arcs[i].out; if (o == 0 || o == at) continue;
        if (dense_of[o] < 0) { dense_of[o] = nsym; symname[nsym++] = n->sigma[o]; } }
    int *ec = calloc(N+1, 4), *lc = calloc(N+1, 4);
    for (int s = 0; s < N; s++) for (int i = n->arc_start[s]; i < n->arc_start[s+1]; i++) {
        int o = n->arcs[i].out; if (o == at) continue; (o == 0 ? ec : lc)[s]++; }
    es = malloc((N+1)*4); ls = malloc((N+1)*4);
    long a = 0, b = 0; for (int s = 0; s < N; s++) { es[s]=a; a+=ec[s]; ls[s]=b; b+=lc[s]; } es[N]=a; ls[N]=b;
    et = malloc(a*4); ew = malloc(a); lt = malloc(b*4); lsym = malloc(b); lw = malloc(b);
    int *ef = calloc(N,4), *lf = calloc(N,4);
    for (int s = 0; s < N; s++) for (int i = n->arc_start[s]; i < n->arc_start[s+1]; i++) {
        Arc *ar = &n->arcs[i]; int o = ar->out; if (o == at) continue;
        if (o == 0) { long p = es[s] + ef[s]++; et[p] = ar->target; ew[p] = cost[ar->in]; }
        else { long p = ls[s] + lf[s]++; lt[p] = ar->target; lsym[p] = (unsigned char)dense_of[o]; lw[p] = cost[ar->in]; } }
    free(n->arcs); n->arcs = NULL;

    /* Push costs forward in the NFA: d(q) = cheapest cost from q to acceptance.
     * Morphology pays for a tag when the morpheme ends, so while a prefix is
     * typed some cheap-looking partial analysis is nearly always alive; when it
     * dies, clamped residuals would undercount the survivors. After pushing, a
     * path's cost so far already includes its cheapest possible completion.
     * NFA states that cannot reach acceptance (d = inf) are dropped outright. */
    {
        int *d = malloc((size_t)N*4); for (int q = 0; q < N; q++) d[q] = 1<<29;
        long tot = a + b; int *rc = calloc(N+1, 4);
        for (long k = 0; k < a; k++) rc[et[k]+1]++;
        for (long k = 0; k < b; k++) rc[lt[k]+1]++;
        for (int q = 0; q < N; q++) rc[q+1] += rc[q];
        int *rs = malloc(tot*4); unsigned char *rw = malloc(tot); int *fl = malloc((size_t)N*4); memcpy(fl, rc, (size_t)N*4);
        for (int q = 0; q < N; q++) {
            for (int k = es[q]; k < es[q+1]; k++) { int p = fl[et[k]]++; rs[p] = q; rw[p] = ew[k]; }
            for (int k = ls[q]; k < ls[q+1]; k++) { int p = fl[lt[k]]++; rs[p] = q; rw[p] = lw[k]; }
        }
        /* Dial's algorithm: costs are small integers */
        int maxd = 4096; int **bk = calloc(maxd, sizeof(int*)); int *bn = calloc(maxd, 4), *bc = calloc(maxd, 4);
        #define BPUSH(dd,q) do{ if(bn[dd]==bc[dd]){ bc[dd]=bc[dd]?bc[dd]*2:64; bk[dd]=realloc(bk[dd],bc[dd]*4);} bk[dd][bn[dd]++]=(q);}while(0)
        for (int q = 0; q < N; q++) if (n->final[q]) { d[q] = 0; BPUSH(0, q); }
        for (int dd = 0; dd < maxd; dd++) for (int i = 0; i < bn[dd]; i++) { int q = bk[dd][i]; if (d[q] != dd) continue;
            for (int k = rc[q]; k < rc[q+1]; k++) { int u = rs[k]; int nd = dd + rw[k];
                if (nd < d[u] && nd < maxd) { d[u] = nd; BPUSH(nd, u); } } }
        int dead = 0, dm = 0; for (int q = 0; q < N; q++) { if (d[q] >= 1<<29) dead++; else if (d[q] > dm) dm = d[q]; }
        fprintf(stderr, "NFA push: d(start)=%d, max d %d, %d of %d states cannot reach acceptance\n", d[0], dm, dead, N);
        /* reweight in place, compacting away arcs into dead states */
        long na = 0, nb = 0; long hist[32] = {0};
        for (int q = 0; q < N; q++) {
            int s0 = es[q], s1 = es[q+1]; es[q] = na;
            if (d[q] < 1<<29) for (int k = s0; k < s1; k++) { int t = et[k]; if (d[t] >= 1<<29) continue;
                int w = ew[k] + d[t] - d[q]; if (w > 255) w = 255; et[na] = t; ew[na] = w; hist[w < 31 ? w : 31]++; na++; }
            int l0 = ls[q], l1 = ls[q+1]; ls[q] = nb;
            if (d[q] < 1<<29) for (int k = l0; k < l1; k++) { int t = lt[k]; if (d[t] >= 1<<29) continue;
                int w = lw[k] + d[t] - d[q]; if (w > 255) w = 255; lt[nb] = t; lsym[nb] = lsym[k]; lw[nb] = w; hist[w < 31 ? w : 31]++; nb++; }
        }
        es[N] = na; ls[N] = nb;
        fprintf(stderr, "NFA arcs kept: %ld eps, %ld labelled (of %ld / %ld); pushed weights:", na, nb, a, b);
        for (int i = 0; i < 32; i++) if (hist[i]) fprintf(stderr, " %d:%ld", i, hist[i]);
        fprintf(stderr, "\n");
        a = na; b = nb;
        free(rc); free(rs); free(rw); free(fl); free(d);
        for (int i = 0; i < maxd; i++) free(bk[i]); free(bk); free(bn); free(bc);
    }
    fprintf(stderr, "weighted lower projection: %ld eps, %ld labelled, %d symbols, CAP %u\n", a, b, nsym, CAP);

    dist = malloc(N); memset(dist, 255, N); touched = malloc((size_t)N * 4);

    arena_cap = 1u << 24; arena = malloc(arena_cap * 4);
    hmask = (1u << 22) - 1; hk1 = calloc(hmask+1, 8); hk2 = malloc((hmask+1) * 8); hval = malloc((hmask+1) * 4);
    scap = 1u << 20; soff = malloc(scap*sizeof(size_t)); slen = malloc(scap*4); sfin = malloc(scap); sfw = malloc(scap);

    uint32_t *set = malloc((size_t)N * 4);
    int cnt; seed(0, 0); closure(); harvest(set, &cnt); reset(); intern(set, cnt);

    /* arcs are streamed: states are processed in id order, which is the file order */
    FILE *f = fopen(argv[2], "wb"); if (!f) { perror(argv[2]); return 2; }
    uint64_t NS = 0, NA = 0; fwrite(&NS,8,1,f); fwrite(&NA,8,1,f); fwrite(&nsym,4,1,f);
    for (int i = 0; i < nsym; i++) { unsigned char L = strlen(symname[i]); fwrite(&L,1,1,f); fwrite(symname[i],L,1,f); }
    uint32_t *out = malloc((size_t)nsym * 12); size_t trn = 0;
    int **mv = malloc(nsym*sizeof(int*)); int *mc = calloc(nsym, 4); unsigned char **mw = malloc(nsym*sizeof(void*));
    for (int k = 0; k < nsym; k++) { mv[k] = malloc((size_t)N*4); mw[k] = malloc(N); }

    clock_t t0 = clock(); size_t done = 0;
    while (done < ns) {
        size_t d = done++;
        if (d % 250000 == 0) fprintf(stderr, "  %zu / %zu states, %zu arcs, pending %.0f MB, hash %.0f MB, %.0fs\n",
            d, ns, trn, arena_n*4/1048576.0, (hmask+1)*20/1048576.0, (double)(clock()-t0)/CLOCKS_PER_SEC);
        memset(mc, 0, nsym*4);
        const uint32_t *S = subset(d); int C = slen[d];
        for (int i = 0; i < C; i++) { int q = QOF(S[i]); unsigned w = WOF(S[i]);
            for (int k = ls[q]; k < ls[q+1]; k++) { int sy = lsym[k]; unsigned nw = w + lw[k];
                mv[sy][mc[sy]] = lt[k]; mw[sy][mc[sy]++] = nw > DMAX ? DMAX : (unsigned char)nw; } }
        int mylen = 0;
        for (int sy = 0; sy < nsym; sy++) {
            if (!mc[sy]) continue;
            for (int i = 0; i < mc[sy]; i++) seed(mv[sy][i], mw[sy][i]);
            closure();
            unsigned aw = harvest(set, &cnt);
            reset();
            int tgt = intern(set, cnt);
            out[3*mylen] = sy; out[3*mylen+1] = aw; out[3*mylen+2] = tgt; mylen++;
        }
        fwrite(&mylen,4,1,f); fwrite(&sfin[d],1,1,f); fwrite(&sfw[d],1,1,f);
        fwrite(out, 4, (size_t)mylen*3, f); trn += mylen;
        if ((d & 4095) == 0) compact(done);
        if (ns > 40000000) { fprintf(stderr, "ABORT: >40M states\n"); return 4; }
    }
    fprintf(stderr, "WEIGHTED DFA: %zu states, %zu arcs, %.0fs\n", ns, trn, (double)(clock()-t0)/CLOCKS_PER_SEC);
    NS = ns; NA = trn; fseek(f, 0, SEEK_SET); fwrite(&NS,8,1,f); fwrite(&NA,8,1,f);
    fclose(f);
    fprintf(stderr, "wrote %s\n", argv[2]);
    return 0;
}
