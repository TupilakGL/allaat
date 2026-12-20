/* Exact cheapest morphological cost of words, straight on the transducer's
   surface side (as wdet.c projects it: '@' arcs dropped), by Dijkstra over
   (state, position). For checking the weighted automaton's approximations.
     nfacost kal.net word...                                             */
#include "fomanet.h"
#include "morphcost.h"
#include <stdint.h>
static Net *n; static int at = -1;
int main(int argc, char **argv){
    n = net_read(argv[1]);
    for (int i = 0; i < n->nsigma; i++) if (n->sigma[i] && !strcmp(n->sigma[i], "@")) at = i;
    int N = n->nstates;
    for (int wi = 2; wi < argc; wi++) {
        const char *w = argv[wi]; int L = (int)strlen(w);
        size_t M = (size_t)N * (L + 1);
        int *dist = malloc(M * sizeof(int)); for (size_t i = 0; i < M; i++) dist[i] = 1 << 29;
        int *parc = malloc(M * sizeof(int)); int *pkey = malloc(M * sizeof(int));
        size_t curk = 0; int cura = -1;
        int cap = 1 << 20; uint64_t *h = malloc(cap * 8); int hn = 0;   /* bucket-free heap of (d<<40|pos<<32|state) */
        #define PUSH(d_,p_,s_) do{ size_t k_=(size_t)(s_)*(L+1)+(p_); if((d_)<dist[k_]){dist[k_]=(d_); parc[k_]=cura; pkey[k_]=(int)curk; if(hn==cap){cap*=2;h=realloc(h,cap*8);} \
            uint64_t v_=((uint64_t)(d_)<<40)|((uint64_t)(p_)<<32)|(uint32_t)(s_); int i_=hn++; h[i_]=v_; \
            while(i_){int q_=(i_-1)/2; if(h[q_]<=h[i_])break; uint64_t t_=h[q_];h[q_]=h[i_];h[i_]=t_;i_=q_;}}}while(0)
        cura = -1; curk = 0;
        PUSH(0, 0, 0);
        int best = -1; char bestpath[512] = "";
        while (hn) {
            uint64_t v = h[0]; h[0] = h[--hn]; int i = 0;
            for(;;){int l=2*i+1,m=i; if(l<hn&&h[l]<h[m])m=l; if(l+1<hn&&h[l+1]<h[m])m=l+1; if(m==i)break; uint64_t t=h[m];h[m]=h[i];h[i]=t;i=m;}
            int d = (int)(v >> 40), p = (int)((v >> 32) & 0xFF), s = (int)(uint32_t)v;
            if (d != dist[(size_t)s * (L + 1) + p]) continue;
            if (p == L && n->final[s]) {
                best = d;
                /* walk back and print the upper symbols of this path */
                const char *syms[400]; int ns = 0; size_t k = (size_t)s * (L + 1) + p;
                while (ns < 400) { int a = parc[k]; if (a < 0) break; syms[ns++] = n->sigma[n->arcs[a].in] ? n->sigma[n->arcs[a].in] : "0"; k = (size_t)pkey[k]; }
                bestpath[0] = 0;
                for (int j = ns - 1; j >= 0; j--) { if (strcmp(syms[j], "@_EPSILON_SYMBOL_@") && strlen(bestpath) < 480) strcat(bestpath, syms[j]); }
                break;
            }
            curk = (size_t)s * (L + 1) + p;
            for (int k = n->arc_start[s]; k < n->arc_start[s+1]; k++) {
                Arc *a = &n->arcs[k]; if (a->out == at) continue;
                cura = k;
                int c = morph_cost(n->sigma[a->in]);
                if (a->out == 0) { PUSH(d + c, p, a->target); continue; }
                const char *o = n->sigma[a->out]; int ol = (int)strlen(o);
                if (p + ol <= L && !memcmp(w + p, o, ol)) PUSH(d + c, p + ol, a->target);
            }
        }
        printf("%-16s exact cost %d   %s\n", w, best, bestpath);
        free(dist); free(h); free(parc); free(pkey);
    }
    return 0;
}
