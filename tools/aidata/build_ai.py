"""Builds the TEST ranking files from the AI-generated prediction data.

    python3 -I tools/aidata/build_ai.py [package-folder]   (from the repo root)

Input:  data/ai-prediction/Kalaallisut-Prediction-Data-v30.0/ (runtime only;
        v5.3 and v1.2 kept beside it) — v30 supplied by the user 2026-12-08,
        v5.3 on 2026-12-07; AI-generated (ChatGPT), unreviewed by native
        speakers, synthetic weights, no licence chosen. See its README,
        runtime/LICENSE.txt and DATA_PROVENANCE.md.
        v30 is a SQLite package: word_scores (real scores) and the one-word
        contexts of context_scores are used; scores become counts as
        round(1000 * e^score) — the keyboard only uses their order. Older
        packages (frequency.tsv + bigrams.json) still build.
Output: ios/Keyboard/kal-ai.frq, ios/Keyboard/kal-ai.bg — loaded instead of
        the (empty) kal.frq / kal.bg when the app's "AI word ranking (test)"
        switch is on.

Only words Oqaasileriffik's analyser (build/kal.dfa) accepts are kept, so
every suggestion is still a valid Greenlandic word: the AI data only changes
the ORDER of suggestions (and adds next-word pairs between accepted words).
"""
import collections, json, math, sqlite3, subprocess, sys, unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
# the package to build from (newest: v30.0 supplied 2026-12-08)
PKG = ROOT / "data/ai-prediction" / (sys.argv[1] if len(sys.argv) > 1 else "Kalaallisut-Prediction-Data-v30.0")
DB = next(iter(sorted((PKG / "runtime").glob("prediction_v*.db"))), None) if (PKG / "runtime").is_dir() else None
KP = ROOT / "KalaallisutEngine/.build/out/Products/Release/kalpredict"
OUT = ROOT / "build/aidata"
DEST = ROOT / "ios/Keyboard"

def norm(w): return unicodedata.normalize("NFC", w).strip().lower()

def count(score): return max(1, round(1000 * math.exp(score)))

weights = collections.Counter()
raw_pairs = collections.Counter()
if DB:
    con = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    for w, sc in con.execute("SELECT word, score FROM word_scores"):
        weights[norm(w)] = max(weights[norm(w)], count(sc))
    for a, n, sc in con.execute("SELECT context, word, score FROM context_scores WHERE context NOT LIKE '% %'"):
        raw_pairs[(norm(a), norm(n))] = max(raw_pairs[(norm(a), norm(n))], count(sc))
    con.close()
else:
    for row in (PKG / "frequency.tsv").read_text(encoding="utf-8").splitlines()[1:]:
        w, c = row.split("\t")
        weights[norm(w)] += int(c)
    for b in json.loads((PKG / "bigrams.json").read_text(encoding="utf-8")):
        raw_pairs[(norm(b["context"]), norm(b["next"]))] += int(b["count"])

r = subprocess.run([str(KP), str(ROOT / "build/kal.dfa"), str(ROOT / "build/kal.frq"),
                    str(ROOT / "build/kal.bg"), "--accepts"],
                   input="\n".join(sorted(weights)) + "\n", capture_output=True, text=True, check=True)
ok = {line.rsplit("\t", 1)[0] for line in r.stdout.splitlines() if line.endswith("\t1")}
kept = {w: c for w, c in weights.items() if w in ok}

pairs = collections.Counter({(a, n): c for (a, n), c in raw_pairs.items() if a in kept and n in kept})

OUT.mkdir(parents=True, exist_ok=True)
(OUT / "kal-ai.freq").write_text("".join(f"{w}\t{c}\n" for w, c in sorted(kept.items())), encoding="utf-8")
(OUT / "kal-ai.bigram").write_text("".join(f"{a}\t{n}\t{c}\n" for (a, n), c in sorted(pairs.items())), encoding="utf-8")
(OUT / "rejected.txt").write_text("".join(f"{w}\n" for w in sorted(set(weights) - ok)), encoding="utf-8")
subprocess.run([str(ROOT / "build/build_freqbin"), str(OUT / "kal-ai.freq"), str(DEST / "kal-ai.frq")], check=True)
subprocess.run([str(ROOT / "build/build_bigrambin"), str(OUT / "kal-ai.bigram"), str(DEST / "kal-ai.frq"),
                str(DEST / "kal-ai.bg")], check=True)
print(f"{len(weights)} AI words, {len(kept)} accepted by the analyser, {len(pairs)} word pairs", file=sys.stderr)
