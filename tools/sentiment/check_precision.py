#!/usr/bin/env python3
"""Precision of each prefix — "exact|family/total" in stems.tsv: of the words the keyboard would
offer for it (cheapest 30 completions), how many the analyser says really
contain the stem. Negated prefixes must also carry +NNGIT.

    python3 check_precision.py            (adds a precision column to stems.tsv)
"""
import subprocess, os
H = os.path.dirname(os.path.abspath(__file__)); B = os.path.join(H, "..", "..", "build")
rows = [l.rstrip("\n").split("\t") for l in open(os.path.join(H, "stems.tsv"), encoding="utf-8") if not l.startswith("#")]
queries = []
for r in rows:
    for p in r[1].split(","):
        if not p.startswith("="): queries.append(p)
    if r[2]: queries.append(r[2])
comp = subprocess.run([os.path.join(B, "prefixcheck"), os.path.join(B, "kal.dfa"), "30"],
                      input="\n".join(queries) + "\n", capture_output=True, text=True).stdout
words = {}
for line in comp.splitlines():
    p, w = line.split("\t"); words.setdefault(p, [])
    if w != "-": words[p].append(w)
allw = sorted({w for ws in words.values() for w in ws})
ana = subprocess.run([os.path.join(B, "foma-src", "foma", "flookup"), os.path.join(B, "kal.foma")],
                     input="\n".join(allw) + "\n", capture_output=True, text=True).stdout
analyses = {}
for line in ana.splitlines():
    if "\t" in line:
        w, a = line.split("\t", 1); analyses.setdefault(w, []).append(a)

def ok(w, lemma, negated, family=False):
    """exact: an analysis has this lemma. family: the lemma is this stem or a
    lexicalised derivation of it (ajorsuseq, ernumassut) — same feeling,
    but a native speaker has to confirm."""
    stem = lemma[:-1] if family and len(lemma) > 3 else lemma
    for a in analyses.get(w, []):
        l = a.split("+")[0].lower()
        if (l.startswith(stem) if family else l == lemma):
            if not negated or "NNGIT" in a or "nngi" in l: return True
    return False

out = [l for l in open(os.path.join(H, "stems.tsv"), encoding="utf-8") if l.startswith("#")][0].rstrip("\n") + "\tprecision\n"
for r in rows:
    lemma = r[0]; parts = []
    for p in r[1].split(","):
        if p.startswith("="): parts.append(f"{p[1:]} (whole word)"); continue
        ws = words.get(p, []); g1 = sum(ok(w, lemma, False) for w in ws); g2 = sum(ok(w, lemma, False, True) for w in ws)
        parts.append(f"{p} {g1}|{g2}/{len(ws)}")
    if r[2]:
        ws = words.get(r[2], []); g1 = sum(ok(w, lemma, True) for w in ws); g2 = sum(ok(w, lemma, True, True) for w in ws)
        parts.append(f"{r[2]} {g1}|{g2}/{len(ws)}")
    out += "\t".join(r[:9]) + "\t" + ", ".join(parts) + "\n"
open(os.path.join(H, "stems.tsv"), "w", encoding="utf-8").write(out)
print(out)
