/* Packs the weighted DFA (wmin output) as KALDFA03 — a factored layout.
 *
 * The weighted automaton refines the plain one: each weighted state is one of
 * several *copies* of a state of the trimmed minimal unweighted DFA (U),
 * differing only in the morphological weights ahead of it. Storing every
 * weighted arc with a full target costs ~4 bytes/arc (92 MB). Instead:
 *
 *   - U is packed exactly like KALDFA02 (label-set ids, deduped targets), and
 *     acceptance / stepping / prefix checks use U alone;
 *   - each U state carries m fixed-width copy records; a record holds the
 *     copy's final weight, its arc-weight vector id, and per arc the *copy
 *     index* at the target — ceil(log2 m(target)) bits, 3.7 on average.
 *
 * Layout (little-endian):
 *   magic[8] "KALDFA03"
 *   u32 nstates(U), nsets, nsym, nwvecs
 *   u32 wbits (width of a wvec id), u32 reserved
 *   u64 off_sym, off_sets, off_dist, off_cbits, off_wvec, off_index, off_data
 *   symbols : nsym * (u8 len, bytes)
 *   sets    : nsets * (u8 n, n * u8 symid)       ascending symid
 *   dist    : nstates * u8   bytes to the nearest final state
 *   cbits   : nstates * u8   bits of a copy index for this state (ceil log2 m)
 *   wvec    : nwvecs * (u8 n, n * u8 weight)
 *   index   : nstates * u32  byte offset into data   (4-aligned)
 *   data    : per state: u16 setid, u8 flags(bit0 final), varint k,
 *             k * varint(zigzag delta target), packed ceil(log2 k)-bit target
 *             indices (byte-padded), varint m, varint L, L * varint wvec id
 *             (the weight vectors this state's copies use), then m records
 *             of R bits:
 *               [4 bits final weight, final states only] | lbits local wvec
 *               index | per arc j: cbits[target_j] bits copy index
 *             lbits = ceil(log2 L); R = (final ? 4 : 0) + lbits + sum_j cbits[target_j]
 * Weights are pushed: every copy has a zero-cost path to acceptance, so the
 * cost of a completion is the sum of weights after the prefix.
 * The start is (state 0, copy 0).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <assert.h>
static void vput(unsigned char**p,uint64_t v){while(v>=128){*(*p)++=(unsigned char)(v|0x80);v>>=7;}*(*p)++=(unsigned char)v;}
static uint64_t zz(int64_t d){return ((uint64_t)d<<1)^(uint64_t)(d>>63);}
static void putbits(unsigned char *base, uint64_t bit, uint32_t v, int nb){   /* base zeroed beforehand */
    for (int i = 0; i < nb; i++) if (v >> i & 1) base[(bit + i) >> 3] |= (unsigned char)(1u << ((bit + i) & 7)); }
typedef struct { uint64_t h; int rep; long cnt; } Key;
static int bykey(const void*a,const void*b){ uint64_t x=((const Key*)a)->h,y=((const Key*)b)->h; return x<y?-1:x>y; }
static int bycnt(const void*a,const void*b){ const Key*x=a,*y=b; if(x->cnt!=y->cnt) return x->cnt>y->cnt?-1:1; return x->h<y->h?-1:x->h>y->h; }

static size_t N; static long long NA; static int nsym; static char sym[256][16];
static size_t *aoff; static unsigned char *asym, *aw; static int *atgt; static unsigned char *fin, *fw;

/* dedupe per-state byte vectors over a subset of states; returns id per state */
static int *dedupe(const unsigned char *vec, const int *states, size_t ns, size_t *nout, int **rep_out){
    Key *k = malloc(ns*sizeof(Key));
    for (size_t i = 0; i < ns; i++) { int s = states[i]; uint64_t h = 1469598103934665603ULL ^ (aoff[s+1]-aoff[s]);
        for (size_t a = aoff[s]; a < aoff[s+1]; a++) { h ^= vec[a] + 1u; h *= 1099511628211ULL; }
        k[i].h = h; k[i].rep = s; k[i].cnt = 1; }
    qsort(k, ns, sizeof(Key), bykey);
    size_t n = 0; for (size_t i = 0; i < ns; i++) { if (n && k[i].h == k[n-1].h) { k[n-1].cnt++; continue; } k[n++] = k[i]; }
    qsort(k, n, sizeof(Key), bycnt);
    Key *srt = malloc(n*sizeof(Key)); for (size_t i = 0; i < n; i++) { srt[i] = k[i]; srt[i].cnt = (long)i; }
    qsort(srt, n, sizeof(Key), bykey);
    int *id = malloc(N*4), *rep = malloc(n*4);
    for (size_t i = 0; i < n; i++) rep[i] = k[i].rep;
    for (size_t i = 0; i < ns; i++) { int s = states[i]; uint64_t h = 1469598103934665603ULL ^ (aoff[s+1]-aoff[s]);
        for (size_t a = aoff[s]; a < aoff[s+1]; a++) { h ^= vec[a] + 1u; h *= 1099511628211ULL; }
        size_t lo = 0, hi = n; while (lo < hi) { size_t m = (lo+hi)/2; if (srt[m].h < h) lo = m+1; else hi = m; }
        id[s] = (int)srt[lo].cnt;
        int r = rep[id[s]]; size_t L = aoff[s+1]-aoff[s];
        if (aoff[r+1]-aoff[r] != L || memcmp(vec+aoff[s], vec+aoff[r], L)) { fprintf(stderr, "hash collision\n"); exit(1); } }
    free(k); free(srt); *nout = n; *rep_out = rep; return id;
}

int main(int argc, char **argv){
    if (argc < 3) { fprintf(stderr, "usage: build_wkaldfa in.wmin out.dfa\n"); return 2; }
    FILE *f = fopen(argv[1], "rb");
    fread(&N,8,1,f); fread(&NA,8,1,f); fread(&nsym,4,1,f);
    for (int i = 0; i < nsym; i++) { unsigned char L; fread(&L,1,1,f); fread(sym[i],L,1,f); sym[i][L]=0; }
    aoff = malloc((N+1)*sizeof(size_t)); asym = malloc(NA); aw = malloc(NA); atgt = malloc(NA*4); fin = malloc(N); fw = malloc(N);
    size_t p = 0; uint32_t t[3];
    for (size_t s = 0; s < N; s++) { int len; fread(&len,4,1,f); fread(&fin[s],1,1,f); fread(&fw[s],1,1,f); aoff[s] = p;
        for (int k = 0; k < len; k++) { fread(t,4,3,f); asym[p]=t[0];
            if (t[1] > 255) { fprintf(stderr, "arc weight %u too large\n", t[1]); return 1; } aw[p]=t[1]; atgt[p]=t[2]; p++; }
        if (fw[s] > 15) { fprintf(stderr, "final weight > 15\n"); return 1; } }
    aoff[N] = p; fclose(f);
    for (size_t s = 0; s < N; s++) for (size_t k = aoff[s]+1; k < aoff[s+1]; k++)
        if (asym[k] <= asym[k-1]) { fprintf(stderr, "arcs not sorted at %zu\n", s); return 1; }

    /* 1. U = minimisation with weights ignored; blk[w] = its U state */
    int *blk = malloc(N*4), *nb = malloc(N*4); for (size_t s = 0; s < N; s++) blk[s] = fin[s];
    { size_t hc = 1; while (hc < N*2) hc <<= 1; size_t hm = hc-1; uint64_t *hk = malloc(hc*8); int *hv = malloc(hc*4); size_t nbk = 2;
      for (int it = 0; it < 400; it++) { memset(hk, 0, hc*8); size_t nn = 0;
        for (size_t s = 0; s < N; s++) { uint64_t h = 1469598103934665603ULL; h ^= blk[s]+1; h *= 1099511628211ULL;
            for (size_t a = aoff[s]; a < aoff[s+1]; a++) { h ^= asym[a]+0x9e37; h *= 1099511628211ULL; h ^= blk[atgt[a]]+1; h *= 1099511628211ULL; }
            h |= 1; size_t i = h & hm; while (hk[i] && hk[i] != h) i = (i+1) & hm; if (!hk[i]) { hk[i] = h; hv[i] = (int)nn++; } nb[s] = hv[i]; }
        memcpy(blk, nb, N*4); if (nn == nbk) break; nbk = nn; }
      free(hk); free(hv); }

    /* 2. BFS over weighted states from the start: gives U numbering (BFS order of
          first appearance, start = 0) and copy numbering (BFS order within U, so
          the start is copy 0 of state 0). */
    size_t NU = 0; int *upos = malloc(N*4), *urep = malloc(N*4); for (size_t s = 0; s < N; s++) upos[s] = -1;
    int *cpos = malloc(N*4); int *mcount = calloc(N, 4); int *wq = malloc(N*4); char *wseen = calloc(N, 1);
    size_t qh = 0, qt = 0; wq[qt++] = 0; wseen[0] = 1;
    while (qh < qt) { int w = wq[qh++]; int b = blk[w];
        if (upos[b] < 0) { upos[b] = (int)NU; urep[NU] = w; NU++; }
        cpos[w] = mcount[upos[b]]++;
        for (size_t a = aoff[w]; a < aoff[w+1]; a++) if (!wseen[atgt[a]]) { wseen[atgt[a]] = 1; wq[qt++] = atgt[a]; } }
    assert(qt == N);
    int *copyw = malloc(N*4); size_t *cbase = calloc(NU+1, sizeof(size_t));   /* weighted state of (u, c) */
    for (size_t u = 0; u < NU; u++) cbase[u+1] = cbase[u] + mcount[u];
    for (size_t s = 0; s < N; s++) copyw[cbase[upos[blk[s]]] + cpos[s]] = (int)s;
    unsigned char *cbits = malloc(NU);
    int maxm = 0; for (size_t u = 0; u < NU; u++) { int b = 0; while ((1 << b) < mcount[u]) b++; cbits[u] = b; if (mcount[u] > maxm) maxm = mcount[u]; }
    fprintf(stderr, "U: %zu states; weighted copies: %zu (max %d per state)\n", NU, N, maxm);

    /* 3. label-sets over U representatives, weight vectors over all weighted states */
    size_t nset, nwv; int *setrep, *wvrep;
    int *setof = dedupe(asym, urep, NU, &nset, &setrep);
    int *allw = malloc(N*4); for (size_t s = 0; s < N; s++) allw[s] = (int)s;
    int *wvof = dedupe(aw, allw, N, &nwv, &wvrep);
    int wbits = 0; while ((1u << wbits) < nwv) wbits++;
    fprintf(stderr, "label-sets: %zu, weight vectors: %zu (%d-bit ids)\n", nset, nwv, wbits);
    if (nset > 65535) { fprintf(stderr, "too many label-sets\n"); return 1; }
    for (size_t i = 0; i < nwv; i++) for (size_t a = aoff[wvrep[i]]; a < aoff[wvrep[i]+1]; a++) if (aw[a] > 255) return 1;

    /* 4. encode */
    size_t cap = 64u<<20; unsigned char *data = malloc(cap); size_t dn = 0; uint32_t *index = malloc(NU*4);
    double recbits = 0;
    for (size_t u = 0; u < NU; u++) {
        int r = urep[u]; size_t n = aoff[r+1] - aoff[r]; int m = mcount[u];
        size_t R = 0;
        size_t need = 64 + n*8 + (size_t)m*12 + 16;
        while (dn + need > cap) { cap *= 2; data = realloc(data, cap); }
        if (dn > UINT32_MAX - need) { fprintf(stderr, "data exceeds 4 GB\n"); return 1; }
        index[u] = (uint32_t)dn; unsigned char *o = data + dn;
        int sid = setof[r]; *o++ = sid & 0xff; *o++ = sid >> 8; *o++ = fin[r] ? 1 : 0;
        int dt[256], k = 0, idxs[256];
        for (size_t j = aoff[r]; j < aoff[r+1]; j++) { int x = upos[blk[atgt[j]]], fnd = -1;
            for (int z = 0; z < k; z++) if (dt[z] == x) { fnd = z; break; }
            if (fnd < 0) { fnd = k; dt[k++] = x; } idxs[j - aoff[r]] = fnd; }
        vput(&o, (uint64_t)k);
        for (int z = 0; z < k; z++) vput(&o, zz((int64_t)dt[z] - (int64_t)u));
        int bits = 0; while ((1 << bits) < k) bits++;
        if (bits) { size_t nbb = (n*bits + 7)/8; memset(o, 0, nbb + 8);
            for (size_t j = 0; j < n; j++) putbits(o, j*bits, (uint32_t)idxs[j], bits);
            o += nbb; }
        vput(&o, (uint64_t)m);
        /* the weight vectors this state's copies use, most common first */
        int loc[1024], lc = 0, lcnt[1024];
        for (int c = 0; c < m; c++) { int v = wvof[copyw[cbase[u] + c]], z;
            for (z = 0; z < lc; z++) if (loc[z] == v) break;
            if (z == lc) { if (lc == 1024) { fprintf(stderr, "too many local wvecs\n"); return 1; } loc[lc] = v; lcnt[lc++] = 0; }
            lcnt[z]++; }
        for (int x = 1; x < lc; x++) for (int y = x; y > 0 && (lcnt[y] > lcnt[y-1] || (lcnt[y] == lcnt[y-1] && loc[y] < loc[y-1])); y--) {
            int tv = loc[y]; loc[y] = loc[y-1]; loc[y-1] = tv; tv = lcnt[y]; lcnt[y] = lcnt[y-1]; lcnt[y-1] = tv; }
        vput(&o, (uint64_t)lc);
        for (int z = 0; z < lc; z++) vput(&o, (uint64_t)loc[z]);
        int lbits = 0; while ((1 << lbits) < lc) lbits++;
        R = (fin[r] ? 4 : 0) + lbits; for (size_t a = aoff[r]; a < aoff[r+1]; a++) R += cbits[upos[blk[atgt[a]]]];
        size_t rb = (R*m + 7)/8;
        while ((size_t)(o - data) + rb + 64 > cap) { size_t off = o - data; cap *= 2; data = realloc(data, cap); o = data + off; }
        memset(o, 0, rb + 8);
        for (int c = 0; c < m; c++) {
            int w = copyw[cbase[u] + c]; uint64_t bit = (uint64_t)c * R;
            if (blk[w] != blk[r]) { fprintf(stderr, "copy mismatch\n"); return 1; }
            if (fin[r]) { putbits(o, bit, fw[w], 4); bit += 4; }
            int z = 0; while (loc[z] != wvof[w]) z++;
            putbits(o, bit, (uint32_t)z, lbits); bit += lbits;
            size_t j = 0;
            for (size_t a = aoff[w]; a < aoff[w+1]; a++, j++) {
                if (asym[a] != asym[aoff[r] + j]) { fprintf(stderr, "label mismatch\n"); return 1; }
                int tu = upos[blk[atgt[a]]]; putbits(o, bit, (uint32_t)cpos[atgt[a]], cbits[tu]); bit += cbits[tu]; }
        }
        recbits += (double)R*m;
        o += rb; dn = o - data;
    }
    fprintf(stderr, "state data: %.2f MB (copy records %.2f MB), index %.2f MB\n", dn/1048576.0, recbits/8/1048576, NU*4/1048576.0);
    (void)wbits;

    /* 5. bytes to nearest final, over U */
    unsigned char *dist = malloc(NU); memset(dist, 0xFF, NU);
    {   size_t *rc = calloc(NU+1, sizeof(size_t));
        for (size_t u = 0; u < NU; u++) { int r = urep[u]; for (size_t a = aoff[r]; a < aoff[r+1]; a++) rc[upos[blk[atgt[a]]]]++; }
        size_t *rs = malloc((NU+1)*sizeof(size_t)), acc = 0;
        for (size_t u = 0; u < NU; u++) { rs[u] = acc; acc += rc[u]; } rs[NU] = acc;
        int *rsrc = malloc(acc*sizeof(int)); unsigned char *rw = malloc(acc); size_t *rf = calloc(NU, sizeof(size_t));
        for (size_t u = 0; u < NU; u++) { int r = urep[u]; for (size_t a = aoff[r]; a < aoff[r+1]; a++) {
            int y = upos[blk[atgt[a]]]; size_t z = rs[y] + rf[y]++; rsrc[z] = (int)u; rw[z] = (unsigned char)strlen(sym[asym[a]]); } }
        /* Dial's buckets. Each bucket is its own array: a state can be queued
           more than once, so a single intrusive next-link per state would let a
           later push corrupt an earlier bucket's list. */
        int *bk[256]; int bn[256], bc[256];
        for (int i = 0; i < 256; i++) { bk[i] = NULL; bn[i] = bc[i] = 0; }
        #define BPUSH(d_, x_) do { if (bn[d_] == bc[d_]) { bc[d_] = bc[d_] ? bc[d_]*2 : 1024; bk[d_] = realloc(bk[d_], bc[d_]*sizeof(int)); } bk[d_][bn[d_]++] = (x_); } while (0)
        for (size_t u = 0; u < NU; u++) if (fin[urep[u]]) { dist[u] = 0; BPUSH(0, (int)u); }
        for (int dd = 0; dd < 255; dd++) for (int i = 0; i < bn[dd]; i++) { int cur = bk[dd][i];
            if (dist[cur] != dd) continue;
            for (size_t z = rs[cur]; z < rs[cur+1]; z++) { int pr = rsrc[z]; int nd = dd + rw[z];
                if (nd < 255 && nd < dist[pr]) { dist[pr] = (unsigned char)nd; BPUSH(nd, pr); } } }
        size_t unreach = 0, maxd = 0; for (size_t u = 0; u < NU; u++) { if (dist[u] == 255) unreach++; else if (dist[u] > maxd) maxd = dist[u]; }
        fprintf(stderr, "dist-to-final: max %zu bytes, %zu states beyond 254\n", maxd, unreach); }

    FILE *o = fopen(argv[2], "wb");
    size_t off_sym = 8 + 24 + 56, symbytes = 0; for (int i = 0; i < nsym; i++) symbytes += 1 + strlen(sym[i]);
    size_t off_sets = off_sym + symbytes, setbytes = 0;
    for (size_t i = 0; i < nset; i++) { int s = setrep[i]; setbytes += 1 + (aoff[s+1]-aoff[s]); }
    size_t off_dist = off_sets + setbytes, off_cbits = off_dist + NU, off_wvec = off_cbits + NU, wvbytes = 0;
    for (size_t i = 0; i < nwv; i++) { int s = wvrep[i]; wvbytes += 1 + (aoff[s+1]-aoff[s]); }
    size_t off_index = (off_wvec + wvbytes + 3) & ~3ull, off_data = off_index + NU*4;
    fwrite("KALDFA03", 8, 1, o);
    uint32_t hh[6] = {(uint32_t)NU, (uint32_t)nset, (uint32_t)nsym, (uint32_t)nwv, (uint32_t)wbits, 0}; fwrite(hh, 4, 6, o);
    uint64_t oo[7] = {off_sym, off_sets, off_dist, off_cbits, off_wvec, off_index, off_data}; fwrite(oo, 8, 7, o);
    for (int i = 0; i < nsym; i++) { unsigned char L = strlen(sym[i]); fwrite(&L,1,1,o); fwrite(sym[i],L,1,o); }
    for (size_t i = 0; i < nset; i++) { int s = setrep[i]; unsigned char nn = aoff[s+1]-aoff[s]; fwrite(&nn,1,1,o); fwrite(asym+aoff[s],1,nn,o); }
    fwrite(dist, 1, NU, o); fwrite(cbits, 1, NU, o);
    for (size_t i = 0; i < nwv; i++) { int s = wvrep[i]; unsigned char nn = aoff[s+1]-aoff[s]; fwrite(&nn,1,1,o); fwrite(aw+aoff[s],1,nn,o); }
    while ((size_t)ftell(o) < off_index) fputc(0, o);
    fwrite(index, 4, NU, o); fwrite(data, 1, dn, o);
    for (int i = 0; i < 16; i++) fputc(0, o);
    long total = ftell(o); fclose(o);
    fprintf(stderr, "TOTAL %s = %.2f MB\n", argv[2], total/1048576.0);
    return 0;
}
