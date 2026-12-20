#!/usr/bin/env python3
"""Turns candidates.tsv into stems.tsv: for each lemma, the surface prefixes a
typed word starts with — affirmative and negated (-nngit-) — derived from forms
the analyser itself generates, so no prefix is guessed.

    python3 build_stems.py > stems.tsv      (needs ../../build/kal.foma)
"""
import subprocess, sys, os
B = os.path.join(os.path.dirname(__file__), "..", "..", "build")
FL = [os.path.join(B, "foma-src", "foma", "flookup")]

def generate(analyses):
    out = subprocess.run(FL + ["-i", os.path.join(B, "kal.foma")], input="\n".join(analyses) + "\n",
                         capture_output=True, text=True).stdout
    res = {}
    for line in out.splitlines():
        if "\t" in line:
            a, s = line.split("\t", 1)
            if s != "+?": res.setdefault(a, []).append(s)
    return res

def lcp(ws):
    p = ws[0]
    for w in ws[1:]:
        while not w.startswith(p): p = p[:-1]
    return p

rows = [l.rstrip("\n").split("\t") for l in open(os.path.join(os.path.dirname(__file__), "candidates.tsv"), encoding="utf-8")
        if l.strip() and not l.startswith("#")]
print("# lemma\tprefixes\tnegated_prefix\tpolarity\temoji\tnegated_emoji\tgloss\tconfidence\tforms")
for row in rows:
    lemma, pos, pol, emo, nemo, gloss, conf = row[:7]
    override = row[7] if len(row) > 7 else ""
    if pos == "W":
        # a whole word the analyser does not know (slang, a name): matched
        # as typed, nothing generated
        print("\t".join([lemma, "=" + lemma.lower(), "", pol, emo, nemo, gloss, conf, lemma.lower()]))
        continue
    extra = []                     # forms whose stem shape differs (participles)
    if pos == "V":
        # intransitive and transitive indicatives: one of the two sets exists
        aff = [f"{lemma}+V+Ind+3Sg", f"{lemma}+V+Ind+1Sg", f"{lemma}+V+Ind+3Pl",
               f"{lemma}+V+Ind+3Sg+3SgO", f"{lemma}+V+Ind+1Sg+2SgO", f"{lemma}+V+Ind+1Sg+3SgO"]
        extra = [f"{lemma}+V+Par+3Sg", f"{lemma}+V+Par+3Sg+3SgO"]
        neg = [f"{lemma}+NNGIT+vv+V+Ind+3Sg", f"{lemma}+NNGIT+vv+V+Ind+3Sg+3SgO"]
    elif pos == "N":
        aff = [f"{lemma}+U+nv+V+Ind+3Sg", f"{lemma}+U+nv+V+Ind+3Pl"]
        neg = [f"{lemma}+U+nv+NNGIT+vv+V+Ind+3Sg"]
    else:
        aff, neg = [f"{lemma}+Interj"], []
    g = generate(aff + extra + neg)
    forms = [s for a in aff for s in g.get(a, [])]
    if not forms:
        print(f"# NOT GENERATED: {lemma} {pos}", file=sys.stderr); continue
    # The stem itself when words start with it (so derived words like
    # "nuannaarneq" match too); otherwise what the generated forms share.
    main = lemma if any(f.startswith(lemma) for f in forms) else lcp(forms)
    prefixes = [main]
    # a participle like "ajussoq" (ajor) does not start with "ajor": give it
    # its own prefix, one letter past the main one's length
    for s in (s for a in aff + extra for s in g.get(a, [])):
        if not s.startswith(main):
            p = s[:len(main) + 1]
            if p not in prefixes: prefixes.append(p)
    if override: prefixes = override.split(",")
    if pos == "Interj": prefixes = ["=" + lemma]        # whole word only
    prefix = ",".join(prefixes)
    nprefix = ""
    for a in neg:
        for s in g.get(a, []):
            i = s.find("nngi")
            if i > 0: nprefix = s[:i + 4]
    allf = forms + [s for a in extra + neg for s in g.get(a, [])]
    print("\t".join([lemma, prefix, nprefix, pol, emo, nemo, gloss, conf, " ".join(allf)]))
