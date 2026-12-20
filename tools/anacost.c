/* flookup output ("surface<TAB>analysis") -> "surface<TAB>min cost" per surface. */
#include "morphcost.h"
#include <stdio.h>
#include <stdlib.h>
static int analysis_cost(char *a){
    int c = 0; char *p = a;
    while ((p = strchr(p, '+'))) { char *q = strchr(p + 1, '+'); char save = 0; if (q) { save = *q; *q = 0; }
        c += morph_cost(p); if (q) *q = save; p = q ? q : p + strlen(p); }
    return c;
}
int main(void){
    char line[1024], cur[512] = ""; int best = 999;
    while (fgets(line, sizeof line, stdin)) {
        line[strcspn(line, "\n")] = 0; if (!*line) continue;
        char *t = strchr(line, '\t'); if (!t) continue; *t = 0; char *a = t + 1;
        if (strcmp(line, cur)) { if (*cur && best < 999) printf("%s\t%d\n", cur, best); snprintf(cur, sizeof cur, "%s", line); best = 999; }
        if (!strcmp(a, "+?")) continue;
        int c = analysis_cost(a); if (c < best) best = c;
    }
    if (*cur && best < 999) printf("%s\t%d\n", cur, best);
    return 0;
}
