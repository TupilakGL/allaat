"""Builds gennemgang.html: a review page for the street names, to open in a
browser (no spreadsheet app needed). It saves the reviewer's choices as
decisions.csv for clean.py.   python3 -I make_review_page.py
Data © OpenStreetMap contributors, ODbL 1.0."""
import csv, json, os
here = os.path.dirname(os.path.abspath(__file__))
rows = list(csv.reader(open(os.path.join(here, 'review.csv'), encoding='utf-8-sig'), delimiter=';'))[1:]
data = [dict(k=r[0], f=r[1], n=r[2], t=r[3], c=int(r[4]), note=r[5]) for r in rows]

# The official address register's spelling (gar-streets.json), as a reference
# for the reviewer only: 'same' when it matches, the register's spelling when
# it is one or two letters off, '' when the register has no such street.
import re
gar = json.load(open(os.path.join(here, 'gar-streets.json'), encoding='utf-8'))['streets']
def norm(s): return re.sub(r'\baqq\b\.?', 'aqq', s.lower()).replace('.', '').replace(' ', '').replace('-', '')
def lev(a, b):
    p = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        c = [i]
        for j, cb in enumerate(b, 1): c.append(min(p[j] + 1, c[j - 1] + 1, p[j - 1] + (ca != cb)))
        p = c
    return p[-1]
gn = {}
for n, towns in gar.items(): gn.setdefault(norm(n), (n, towns))
reg_towns = {t for _, ts in gn.values() for t in ts}
for r in data:
    k = norm(r['n'])
    if k in gn:
        r['o'] = 'same'; continue
    best = None
    for gk, (gname, towns) in gn.items():
        if gk[:2] != k[:2] or abs(len(gk) - len(k)) > 2: continue
        d = lev(gk, k)
        if d <= 2 and (r['t'] in towns or not towns) and (best is None or d < best[0]):
            best = (d, gname)
    r['o'] = best[1] if best else ('' if r['t'] in reg_towns else 'n/a')
print(sum(r['o'] == 'same' for r in data), 'same as the register,',
      sum(r['o'] not in ('same', '', 'n/a') for r in data), 'spelled differently,',
      sum(r['o'] == '' for r in data), 'not in it (town covered),', sum(r['o'] == 'n/a' for r in data), 'town not covered')
html = open(os.path.join(here, 'review_template.html'), encoding='utf-8').read()
open(os.path.join(here, 'gennemgang.html'), 'w', encoding='utf-8').write(
    html.replace('/*DATA*/[]', json.dumps(data, ensure_ascii=False)))
print(len(data), 'rows → gennemgang.html')
