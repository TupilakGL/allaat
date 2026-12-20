# KalaallisutEngine

The prediction engine as a Swift package, for embedding in the iOS keyboard extension.

```swift
let p = try Predictor(dfaPath: dfa, freqPath: frq, bigramPath: bg)

p.isValid("illoqarfimmi")            // true
p.isValid("Facebookimi")             // false — unlexicalised stem
p.complete("Illoqarfi", limit: 8)    // Illoqarfiit, Illoqarfimmi, … (case-folded lookup)
p.nextWords(after: "Kalaallit")      // Nunaanni, Nunaat, Nunaata (bigrams)
```

Each `Suggestion` carries `word`, `frequency`, and `fromMorphology` — true when the
form came from the automaton rather than the corpus, which in a polysynthetic
language is routine rather than exceptional.

## Design

Both data files are **memory-mapped, never loaded**. A keyboard extension gets
roughly 60–80 MB before jetsam; mapped pages are clean and file-backed, so the
kernel evicts them under pressure instead of the extension being killed. The
mapping is opened `MADV_RANDOM`, because access to the automaton is scattered
and default read-ahead works against it.

The query path does no allocation beyond the returned strings: state decoding
writes into a caller-owned `State`, and the corpus search keeps only the best
`limit` candidates by insertion into a small sorted array.

All loads are unaligned (`loadUnaligned`) — every offset in these formats is
byte-packed, so Swift's default aligned `load` would trap.

## Files

| | |
|---|---|
| `MappedFile.swift` | mmap wrapper, unaligned little-endian reads |
| `CaseFold.swift` | first-character case folding (A–Z, Æ Ø Å) |
| `KalBigram.swift` | next-word bigram table |
| `KalDFA.swift` | the surface automaton — `accepts`, `walk`, `step`, `distanceToFinal` |
| `KalFreq.swift` | sorted corpus frequency table, prefix range search |
| `Predictor.swift` | corpus ranking + morphological fallback |

## Equivalence with the C reference

The Swift port is not trusted on spot checks. `make swift` (from `tools/`) runs
the unit tests and then diffs `kalpredict --batch` against the C `kalbatch` over
tens of thousands of prefixes; they must be **byte-identical**.

That test earned its keep. It caught a real ranking bug the moment it ran: the C
side capped its candidate pool at 8192, and since the corpus range is sorted
alphabetically, a prefix like `a` truncated to the first 8192 entries *before*
ranking — quietly dropping the most frequent words. Both sides now use bounded
top-K selection with no cap.

## Prediction order

1. **corpus**, by frequency desc, then length asc, then bytewise — what people type;
2. **morphology**, shortest first — the infinite tail no corpus holds.

Both sides implement the same total order, which is what makes byte-identical
output achievable.

## Searching the automaton

Fanout averages ~27, so a blind walk to depth 7 is exponential — 531k nodes at
depth 4 alone for a single prefix. The original implementation capped the queue,
which made it both incomplete *and* wrong: it returned longer completions before
shorter ones, because a full-capacity queue stopped expanding high-fanout states
while low-fanout ones still enqueued, so the frontier was no longer a clean
prefix of BFS order.

`KALDFA02` therefore stores, per state, the **distance in bytes to the nearest
final state** (max 37; 389 states unreachable). A branch is entered only when it
can still reach a final state within the remaining budget. The search became both
correct and dramatically cheaper — 0.010 ms versus 0.166 ms, and it now finds
completions the capped search missed entirely.

## Performance

| | |
|---|---|
| prediction (release) | 0.013 ms/query |
| prediction (test build) | 0.089 ms/query |
| C reference | 0.006 ms/query |

A keyboard frame budget is ~16 ms. Swift is about 2× the C reference and still
three orders of magnitude inside it.

## Requirements

`build/kal.dfa` (KALDFA02) and `build/kal.frq` (KALFRQ01), produced by
`cd tools && make all`. The tests locate them relative to the package and will
say so if they are missing.
