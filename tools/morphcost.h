/* Morphological cost of an analysis symbol — how "ordinary" the word it
   builds is. Lower is more ordinary. A word's cost is the sum over its
   cheapest analysis. Derived from the .oxt's own analyses only.

   Costs are in HALF units (a plain inflection = 2), so possessives and
   questions can sit at 1.5 units (3): above plurals and cases, which win a
   tie, far below where they were. Tuned with evalpred.c on 21,246 everyday
   forms of 2,000 stems. */
#ifndef MORPHCOST_H
#define MORPHCOST_H
#include <string.h>
#include <ctype.h>

static int tag_is(const char *s, const char *t){ return !strcmp(s, t); }

static int morph_cost(const char *s){
    /* Some endings are not single tag symbols but spelled out on the
       analysis side: a bare "+" then letters ("+AA", "+TAAQ", "+TTAARLI",
       "+GUUQ"). The bare "+" only ever starts such a tag, so it carries the
       cost of one morpheme — without this those clitics were free, and
       "illuaa" (illu+AA) outranked "illut". */
    if (s && s[0] == '+' && !s[1]) return 4;
    if (!s || s[0] != '+' || !s[1]) return 0;          /* stem letters, punctuation */
    if (tag_is(s,"+nn")||tag_is(s,"+nv")||tag_is(s,"+vn")||tag_is(s,"+vv")) return 0;
    /* part of speech */
    static const char *zero[] = {"+N","+V","+Prop","+Pron","+part","+Num","+Interj",
        "+PersPron","+DemPron","+IndefPron","+IntPron","+ReflPron","+DivPron",
        "+Abs","+Sg","+Ind","+3Sg",0};
    for (int i=0; zero[i]; i++) if (tag_is(s,zero[i])) return 0;
    static const struct { const char *t; int c; } tab[] = {
        /* Possessives ("his house", "my father") and questions to "you" are
           everyday language; priced at 2–4 units they were almost never
           suggested (evalpred: "his" 15 %, "my" 18 %, "…you?" 64 % early).
           At 1 unit they pushed plurals out; 1.5 (3 here) keeps both. */
        {"+Rel",2},{"+Lok",2},{"+Pl",2},{"+Par",2},{"+Cau",2},{"+3SgO",2},{"+1Sg",2},
        {"+3Pl",2},{"+Refl",2},{"+Loan",2},{"+Ord",2},
        {"+3SgPoss",3},{"+1SgPoss",3},{"+Int",3},{"+2Sg",3},
        {"+Trm",4},{"+Abl",4},{"+Ins",4},{"+Con",4},{"+Imp",4},{"+Inf",4},
        {"+1Pl",4},{"+4Sg",4},{"+4Pl",4},{"+3PlO",4},{"+1SgO",4},{"+2SgO",4},
        {"+3PlPoss",4},{"+2SgPoss",4},{"+1PlPoss",4},{"+Attr",4},{"+Comp",4},{"+Coll",4},
        {"+Via",6},{"+Aeq",6},{"+Opt",6},{"+InfNeg",6},{"+Ite",6},{"+2Pl",6},{"+Du",6},
        {"+1PlO",6},{"+2PlO",6},{"+4SgO",6},{"+4PlO",6},{"+Abbr",6},
        {"+4SgPoss",6},{"+4PlPoss",6},
        {"+2PlPoss",8},{"+1Du",8},{"+Vok",8},{"+Arch",8},{"+Mailadresse",12},
        {0,0}};
    for (int i=0; tab[i].t; i++) if (tag_is(s,tab[i].t)) return tab[i].c;
    /* ALL-CAPS morphemes: derivations and clitics, possibly fused with '=' or
       with trailing category/extra tags ("+UTE=TUQAQ=SSAQ+nn", "+NIAR+TempPart").
       2 per morpheme, 1 per extra camel-case tag. */
    int cost = 0; const char *p = s;
    while (*p) {
        if (*p == '+' || *p == '=') p++;
        const char *q = p; int caps = 1, len = 0;
        while (*q && *q != '+' && *q != '=') { if (islower((unsigned char)*q)) caps = 0; q++; len++; }
        if (len) {
            if (caps && len >= 1) cost += 4;
            else if (strcmp(p, "nn") && strncmp(p,"nn",2) && strncmp(p,"nv",2) &&
                     strncmp(p,"vn",2) && strncmp(p,"vv",2)) cost += 2;
        }
        p = q;
    }
    return cost ? cost : 2;                             /* unknown tag: mildly unusual */
}
#endif
