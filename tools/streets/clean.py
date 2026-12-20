"""Cleans the street names extracted from OpenStreetMap (osm-streets.tsv) into
the list Allaat offers under its "Place names" switch.

    python3 -I clean.py osm-streets.tsv

Writes streets.txt (one name per line, most-used first: what the app ships)
and review.csv (every name, kept or dropped, with the reason, for review by a
Greenlandic speaker; put "nej" in the first column to drop a name, or a
spelling in the second to correct it, save it as decisions.csv and run again).

Data © OpenStreetMap contributors, ODbL 1.0 — see osm-streets.tsv.
"""
import csv, os, re, sys, unicodedata

src = sys.argv[1]
here = os.path.dirname(os.path.abspath(src))
rows = []
for line in open(src, encoding='utf-8'):
    if line.startswith('#') or not line.strip():
        continue
    cat, name, n, town = line.rstrip('\n').split('\t')
    rows.append((cat, unicodedata.normalize('NFC', name), int(n), town))

# The reviewer's decisions: a review.csv filled in and saved as decisions.csv.
decisions = {}
rev = os.path.join(here, 'review.csv')
dec = os.path.join(here, 'decisions.csv')
if os.path.exists(dec):
    with open(dec, encoding='utf-8-sig', newline='') as f:
        text = f.read()
    # Numbers and Excel may save with commas instead of semicolons.
    head = text.split('\n', 1)[0]
    r = csv.reader(text.splitlines(), delimiter=';' if head.count(';') >= head.count(',') else ',')
    next(r, None)
    for row in r:
        if len(row) >= 3:
            keep, fix, name = row[:3]
            decisions[name.strip()] = (keep.strip().lower(), fix.strip())

towns = set(open(os.path.join(here, 'towns.txt'), encoding='utf-8').read().split('\n')) - {''}

STREET = re.compile(r'(aqq|vej\b|vej$|gade|sti\b|bakken|plads|torv|allé|akia|qaava|saqqaa|tunua|mut$)', re.I)
NOT_STREET = re.compile(r'\b(Trail|trailmarks|Road|Street|Way|Path|route|Bridge|footbridge|Airport|Hut|segment|'
                        r'waterfall|watefall|security|baggage|gates|Kiosk|Café|Cafe|Grill|klub|Ambulatori|MHz|'
                        r'Kolligie|A\.S\.I\.P|GUX|Foto|Strik|Kontoforsyning)\b|[()/&]', re.I)

def why_dropped(cat, name, n, srcs_road):
    if re.search(r'\d', name):
        return 'number (building or house number)'
    if name in towns:
        return 'already a town or settlement name'
    if NOT_STREET.search(name):
        return 'not a street'
    if len(name) < 4:
        return 'too short'
    if len(name.split()) > 4:
        return 'too long to be a street name'
    return ''

def tidy(name):
    """Obvious slips in the data: a missing space between words."""
    fixed = re.sub(r'(?<=[a-zæøå])(?=[A-ZÆØÅ][a-zæøå])', ' ', name)
    # a name typed all in lower case: capital first letter, as in addresses
    return fixed[0].upper() + fixed[1:]

# Merge spellings that differ only in case; the most-used one wins, then the
# one with more capitals (street-name style).
groups = {}
for cat, name, n, town in rows:
    key = tidy(name).lower()
    groups.setdefault(key, []).append((cat, tidy(name), n, town, name))

def lev(a, b):
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]

# A name one letter away from a more-used name in the same town is most
# likely a misspelling of it (Imilersuup / Imiilersuup Aqqutaa).
best = {k: max(vs, key=lambda v: v[2]) for k, vs in groups.items()}
total = {k: sum(v[2] for v in vs) for k, vs in groups.items()}
def better(k):
    """Which of two spellings to keep: one the analyser knows, "Aqq." with
    its full stop, ng rather than nq, then the more used."""
    cat, name = best[k][0], best[k][1]
    return (cat == 'greenlandic-known', not re.search(r'\bAqq$', name), 'nq' not in name, total[k])
likely_typo = {}
keys = sorted(groups)
for a in keys:
    for b in keys:
        if a < b and a[:2] == b[:2] and abs(len(a) - len(b)) <= 1 and best[a][3] == best[b][3] \
                and not re.search(r'\d', a + b) and lev(a, b) == 1:
            lo, hi = (a, b) if better(a) < better(b) else (b, a)
            likely_typo[lo] = best[hi][1]

out, review = [], []
for key, vs in groups.items():
    vs.sort(key=lambda v: (-v[2], -sum(c.isupper() for c in v[1])))
    cat, name, _, town, orig = vs[0]
    n = sum(v[2] for v in vs)
    notes = []
    if orig != name:
        notes.append(f'tidied (OSM: {orig})')
    if len(vs) > 1:
        notes.append('merged: ' + ', '.join(v[4] for v in vs[1:]))
    if 'Aqq' in name and re.search(r'\bAqq\.?$', name):
        notes.append('abbreviated "Aqq." as in the addresses')
    if 'nq' in name:
        notes.append('nq: typo for ng?')
    if cat == 'danish':
        notes.append('Danish')
    elif cat == 'greenlandic-unknown':
        notes.append('word not known to the analyser')
    dropped = why_dropped(cat, name, n, None)
    if not dropped and key in likely_typo:
        dropped = f'likely a misspelling of {likely_typo[key]} (or a variant; put ja to keep)'
    keep, fix = decisions.get(name, ('', ''))
    if keep == 'nej' and not dropped:
        dropped = 'removed by review'
    if keep == 'ja' and dropped.startswith('likely a misspelling'):
        dropped = ''
    review.append(('nej' if dropped else 'ja', fix, name, town, n, dropped or '; '.join(notes)))
    if not dropped:
        out.append((n, fix or name))

out.sort(key=lambda v: (-v[0], v[1]))
with open(os.path.join(here, 'streets.txt'), 'w', encoding='utf-8') as f:
    f.write(''.join(name + '\n' for _, name in out))
review.sort(key=lambda r: (r[0] == 'nej', r[3], r[2]))
with open(rev, 'w', encoding='utf-8-sig', newline='') as f:
    w = csv.writer(f, delimiter=';')
    w.writerow(['Keep? (ja/nej)', 'Correct spelling', 'Street name', 'Nearest town (approx.)', 'OSM objects', 'Note'])
    w.writerows(review)
print(len(out), 'kept,', sum(r[0] == 'nej' for r in review), 'dropped')

# The app's copy: KalaallisutEngine/Sources/KalaallisutEngine/StreetNameData.swift
swift = os.path.join(here, '..', '..', 'KalaallisutEngine', 'Sources', 'KalaallisutEngine', 'StreetNameData.swift')
with open(swift, 'w', encoding='utf-8') as f:
    f.write('// Generated by tools/streets/clean.py from tools/streets/osm-streets.tsv — do not edit.\n')
    f.write('// Street names © OpenStreetMap contributors, ODbL 1.0 (https://www.openstreetmap.org/copyright).\n\n')
    f.write('extension PlaceNames {\n    /// Greenland\'s street names, most used first.\n    static let streets: [String] = [\n')
    for _, name in out:
        f.write('        "' + name.replace('\\', '\\\\').replace('"', '\\"') + '",\n')
    f.write('    ]\n}\n')
print('wrote', os.path.normpath(swift))
