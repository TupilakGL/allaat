# Allaat — Greenlandic (Kalaallisut) keyboard for iOS

Allaat is a keyboard for Kalaallisut (West Greenlandic) with word prediction built on
Oqaasileriffik's Kukkuniiaat morphological analyser. It is on the App Store as
**Allaat**; see [allaat.com](https://allaat.com).

## Licence

Allaat is free software under the **GNU General Public License, version 3** ([LICENSE](LICENSE)).

* Morphology: [`giellalt/lang-kal`](https://github.com/giellalt/lang-kal) by Oqaasileriffik,
  the Greenland Language Secretariat (GPL-3.0+), used with permission and with an App Store
  exception (see [Licensing](#licensing)).
* Word ranking data in [`data/ai-prediction/`](data/ai-prediction/): made with ChatGPT
  (OpenAI) for Allaat and released under GPL-3.0 ([LICENSE-NOTE.md](data/ai-prediction/LICENSE-NOTE.md)).
* Street names: © OpenStreetMap contributors, Open Database License (ODbL).

## Not in this repository

* **`Kukkuniiaat.oxt`** (Oqaasileriffik's spell checker, v0.3.3) is the input to the build.
  Get it from Oqaasileriffik (or build it from `giellalt/lang-kal`) and put it in the
  repository root.
* **Greenland's address register (GAR)** data used to review street names.

## Building

```bash
(cd tools && make all)      # Kukkuniiaat.oxt -> build/kal.dfa, kal.frq, kal.bg
python3 tools/genproj.py    # writes ios/Kukkuniiaat.xcodeproj
open ios/Kukkuniiaat.xcodeproj
```

---

## How the engine works

## What the source data actually is

`Kukkuniiaat.oxt` is Oqaasileriffik's *Kukkuniiaat* spell checker v0.3.3 — a LibreOffice
extension that shells out to `flookup`. It contains **no word list**. The payload is
`lib/foma/kal.foma`: a gzipped **foma** finite-state transducer, 166 MB decompressed.

| property | value |
|---|---|
| states | 397,841 |
| arcs | 13,068,139 |
| cyclic | yes — the language is **infinite** |
| upper side | morphological analysis (3,771 symbols: `+3SgPoss`, `+GALUAR=SINNAA`, `+Abs`, …) |
| lower side | surface text (134 symbols: letters, æøå, digits, punctuation) |

This is the right shape for a polysynthetic language: Kalaallisut word forms cannot be
enumerated into a list, so prediction has to run against the morphology itself.

Two facts worth knowing up front:

* **`@` arcs** are compound/hyphenation joins leading into a permissive region. They must be
  dropped for prediction or the suggestions fill with junk.
* The FST does **not** accept arbitrary stems — `Facebookimi` and `xyzimi` are rejected.
  There is no separable "guesser" subgraph; the high-fanout states are load-bearing for
  ordinary words (deleting them breaks `illu` and `oqarpoq`).

## The engine

The pipeline turns the transducer into a compact, memory-mapped **surface acceptor** — the
projection of the lower side, which is exactly "all well-formed Greenlandic word forms".

```
kal.foma  397,841 states / 13,068,139 arcs
   ↓  project to lower side, drop '@', trim
          397,815 states / 12,029,425 arcs  (11.46M ε)
   ↓  ε-removal + determinization (subset construction)
        3,099,291 states / 52,974,260 arcs   = 419 MB raw
   ↓  Moore partition refinement (minimization)
          644,613 states / 11,461,714 arcs   = 57 MB flat
   ↓  KALDFA packing
          644,613 states                     = 23.8 MB  ← ships in the app
```

This is the unweighted automaton. The app now ships its weighted successor (KALDFA03,
34.4 MB), which adds a morphological cost to every word — see
[Ranking by how the word is built](#ranking-by-how-the-word-is-built).

Minimization is what makes this viable: determinization creates millions of states
distinguished only by *which analysis* produced them, and those are surface-equivalent.

### Why 23.8 MB and not 57 MB

Two structural properties of the minimized automaton, both measured rather than assumed:

* All 644,613 states share only **4,382 distinct arc-label-sets** → the label set is stored
  once and referenced by a 2-byte id, instead of a symbol byte per arc.
* States have far fewer distinct *targets* than arcs (ratio **0.43**; one 27-arc state has
  4 targets) → targets are deduplicated per state and referenced by packed
  `ceil(log2 k)`-bit indices.

This matters because an iOS keyboard extension gets roughly 60–80 MB total before jetsam.
23.8 MB memory-mapped (clean, file-backed, evictable pages) leaves real headroom.

### Verification

* 18/18 hand-picked valid forms accepted, 6/6 junk strings rejected.
* **400,000-string differential test** against the pre-packing reference automaton
  (136,819 accepted by reference): **0 mismatches**.
* Completion query: **0.166 ms** average — a keyboard frame budget is ~16 ms.

## Layout

```
Kukkuniiaat.oxt     source data (not modified)
ios/                Xcode project: container app + keyboard extension
KalaallisutEngine/  Swift package: prediction engine + keyboard UI
tools/              build pipeline (C) + Makefile
  fomanet.h         reader for foma's ##foma-net 1.0## serialization
  morphcost.h       morphological cost of each analysis symbol
  wdet.c            cost pushing + weighted determinization (surface side)
  wmin.c            weight pushing + weighted minimization
  build_wkaldfa.c   KALDFA03 factored packer
  kaldfa.h          the compact format: reader, accept, step, ranked completion
  wverify.c         packed file vs the unpacked weighted automaton
  det.c, minimize.c unweighted reference automaton, for the acceptance difftest
  difftest.c        differential test vs reference
  complete_api.c    prefix completion + benchmark
build/kal.dfa       34.4 MB — the artifact the keyboard ships
```

```bash
cd tools && make all      # full pipeline, ~20 min, ~3 GB RAM
make verify               # correctness checks
make swift                # build Swift engine, test it, diff it against C
make demo                 # sample predictions + benchmark
```

## Prediction sources

**The keyboard predicts from Kukkuniiaat's analyser**, compiled from the `.oxt` into
`kal.dfa`, and every suggestion is a word the analyser accepts. No scraped text ships in
it: `kal.frq` and `kal.bg` are built empty. Suggestions are ordered by the word-ranking
data in [`data/ai-prediction/`](data/ai-prediction/) (built by [`tools/aidata/`](tools/aidata/)).

Without that ranking data:

* **No notion of how common a word is.** Ranking comes from how each word is *built*
  (below), so a lexicalised stem outranks a frequent derived form: `illoqarfi` offers
  `illoqarfiliarpoq` ("goes to town", a stem of its own in the analyser) before
  `illoqarfik` (illu+QAR+VIK).

Case folding still works in both directions — sentence-start `Angut` predicts, and
lowercase `europ` reaches `Europa` — through the analyser itself.

## Ranking by how the word is built

Completions are ranked by the analyser's own analyses. Every analysis
symbol has a cost ([tools/morphcost.h](tools/morphcost.h)): letters, part of speech and
the unmarked forms (`+Abs +Sg`, `+Ind +3Sg`) cost 0, inflections 1–4, each derivational
or clitic morpheme 2. A word costs as much as its **cheapest** analysis, so a lexicalised
stem in citation form is 0 and `illoqarfik` (illu+QAR+nv+VIK+vn+N+Abs+Sg) is 4.

```
prefix    shortest-first (before)          by construction (now)
oqarp     oqarpa  oqarpaa  oqarpai         oqarpoq  oqarpaluk  oqarporaa
mee       meeqaa  meeqat   meeraa          meeraq   meerpoq    meertoq
atuarf    …                                atuarfik atuarfingaa atuarfittaaq
qimm      …                                qimmeq   qimmeraa   qimmiaraq
```

**Cost is weighed against length.** Ranking purely by cost (length only breaking ties)
let long, rarely typed stems fill all three slots, so everyday forms — `illut` "houses",
`illumi` "in the house" — were never offered. Completions are ordered by
`5 × cost + 3 × letters`, i.e. one unit of cost weighs 5/3 of a letter, and a name
reached by case folding (typing `illu` reaching `Illum`) pays 2 extra units.

**Spelled-out tags.** Some endings are not tag symbols in the transducer but spelled
out on the analysis side — a bare `+` then letters (`+AA`, `+TAAQ`, `+TTAARLI`,
`+GUUQ`). They were priced at 0, so emphatic clitic forms (`illuaa`, `Illumaa`)
outranked plain ones. The bare `+` now costs one morpheme.

**Possessives and questions.** Priced at 2–4 units, "his house", "my father" and
"…you?" were almost never suggested. They now cost 1.5 units — above plurals and
cases (which win a tie of equal length), well below where they were. To allow
half steps, costs are kept in half units throughout (`morphcost.h`, `WCAP 4`).

Measured on 21,246 everyday forms of 2,000 stems sampled from the lexicon (plural,
cases, possessives, persons, questions, negation, "will / can / wants / has …ed";
`tools/evalpred.c`) — how early the keyboard offers each among its three suggestions:

```
                                 suggested before typed in full   letters saved
cost only, clitics free          (first sample) 71.8 %            12.7 %
+ clitics priced, cost vs length 91.1 %                           16.2 %
+ possessives/questions at 1.5   99.2 %                           17.0 %
        "his …"    14.7 % → 89.4 %      "my …"   18.3 % → 99.5 %
        "…you?"    63.8 % → 97.9 %      plurals  98.9 % → 98.9 %
```

What the three suggestions look like now: `illu` → illuku illup illut, `qimm` →
qimmeq qimmip qimmit, `illoqarfi` → illoqarfik illoqarfigaa illoqarfia, `atuarf` →
atuarfik atuarfia atuarfiit, `kalaall` → kalaallip kalaallit kalaallarik.

How it is compiled (`make all`):

```
kal.foma  → push costs forward in the transducer, drop states that cannot finish
          → weighted determinization; the residual cost between parallel analyses
            is capped at 2 (exact costs do not terminate in memory; cap 0 loses
            the ranking, cap 1 scores 89%)            4.2M states,  30M arcs
          → weight pushing + weighted minimization    2.5M states,  18M arcs
          → KALDFA03 factored packing                 34.4 MB
```

Packed naively the weighted automaton is 92 MB: its 18M arcs almost all go to distinct
targets. But every weighted state is a *copy* of a state of the plain automaton —
which, with dead arcs trimmed, has only 427k states and 2.9M arcs. KALDFA03 stores the
plain automaton once and, per state, fixed-width copy records: final weight, a
weight-vector index, and per arc the copy reached at the target (3.7 bits on average).
Acceptance and stepping use the plain automaton unchanged; ranked completion is an
exact best-first search over (state, copy), ordered by (cost, length, bytes).
Prediction takes 0.23 ms; the file is smaller than the unweighted one it replaces.

To browse it all — every stem in the analyser, its forms, their costs and when
the keyboard suggests them — use the Mac app in [tools/Explorer](tools/Explorer/README.md).

Checks: `make verify` (0 mismatches against the unpacked weighted automaton on 300k
strings and 1,144 prefixes), `make swift` (C and Swift identical on 4,822 prefixes).

## Status

**Done**

* engine: FST → verified 23.8 MB mmap-able automaton, prefix completion at 0.166 ms;

* Swift port: [`KalaallisutEngine`](KalaallisutEngine/README.md), verified byte-identical
  to the C reference over 50,000 prefixes and 60,000 acceptance checks, building for iOS.

* iOS keyboard: [`ios/`](ios/README.md) — QWERTY Greenlandic layout (æ ø å on long press), live
  suggestion strip, container app with an in-app keyboard preview. Builds for device
  and simulator; verified running.

## Licensing

The upstream source of this FST is [`giellalt/lang-kal`](https://github.com/giellalt/lang-kal),
licensed **GPL-3.0+**; the bundle also ships foma's GPLv2.

**Permission to use the code confirmed (2026-09-21).** Tino Didriksen, maintainer of
`giellalt/lang-kal`, replied to a permission request with Oqaasileriffik cc'd:

> Kukkuniiaat er open source under GPL-3.0+ licensen. Den bygges af koden i
> https://github.com/giellalt/lang-kal. Så du og alle andre må gerne benytte koden til
> videreudvikling.

("Kukkuniiaat is open source under the GPL-3.0+ license, built from the code at
giellalt/lang-kal — so you and everyone else are welcome to use the code for further
development.")

This settles the practical concern: using Oqaasileriffik's language data and code for this
project is welcomed, not merely tolerated. Building and installing on your own device has
always been fine and remains so.

**App Store exception granted (2026-11-10).** Oqaasileriffik added an additional permission
under GPL-3.0 section 7 to `giellalt/lang-kal` (`LICENSE.exception.md`) that allows Allaat
to be distributed through Apple's App Store, on the condition that Allaat's complete source
code is published under GPL-3.0 outside the App Store. This repository is that publication.
