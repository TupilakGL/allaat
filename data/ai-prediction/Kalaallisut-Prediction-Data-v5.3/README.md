# v5.3 optional ranking data

The legacy-compatible runtime exports are unchanged in format. New optional files under `ranking/` are data only. To try the ranking: use `word_scores.score` descending, then word ascending for prefix completion. For next-word prediction, use `context_scores` for the longest matching last 1–3 words (normalized lowercase NFC), then `rank` ascending. Rows combine shorter contexts; unknown contexts should return no suggestions. For arbitrary typed suffixes, `character_probabilities` gives type-based conditional probabilities for contexts of length 0–5; `^` denotes start and `$` end. These do not certify valid words. `parameters.json` provides selected weights and results; the character component may be zero if not selected by development testing. All probabilities/counts originate in AI-generated data, not usage telemetry.

17 development sentences are separate from training and the previous 31-sentence synthetic holdout. Coefficients frozen from v5.2; the old holdout has been reused across releases and is not a fresh independent test. The ranking is optional, not automatically applied by your keyboard. For a controlled comparison, do not replace existing weights until device/native-speaker tests. No application code.

# Kalaallisut Prediction Data v5.3 — independent AI edition

Stage 1 development release, not a validated production dictionary. 6722 word forms, 2406 inherited plus new AI sentence examples; 100 new forms and 141 new sentences. The 10,000-word and 5,000-sentence goals are not met. No Oqaasileriffik, GiellaLT or external corpus/dictionary imported in this release. Historical provenance inherited; no independent audit. No application code or API needed.

## Integration
Use `prediction.db`, `dictionary.json`, `frequency.tsv`, `words.txt`, `bigrams.json`, `trigrams.json`, and `model.tsv` as before. Runtime SQLite schema and user_version preserved. All original data formats and existing ranking semantics retained. New sentences are individually AI-authored, not speaker-validated. New counts are additive synthetic counts. Optional `fourgrams.db` and `characters.db` rebuilt. `surface_endings.tsv` contains up to 2,000 literal endings, not linguistic suffixes. No new morphology rules.

## Updated alternative corpus counts
`corpus_counts/corpus_counts.db` and grams1–4 TSV exports count occurrences only in shipped synthetic sentence examples. No inherited ranking weights added; unknown legacy tokens excluded from each affected n-gram. Punctuation separates clauses; Unicode NFC/casefold normalization. These counts are not population frequencies. This is an optional alternative dataset, not a replacement for the main runtime. Tables grams1..grams4 have columns word1..wordN and count. No inference code included.

## Repeated benchmark
`benchmark/heldout.jsonl` contains 31 unchanged v5.0 synthetic examples, excluded from this release's training set by normalized exact matching. `benchmark/results.json` defines metrics and comparison against v5.2; per-case results in TSV. Possible near-duplicates and dictionary overlap remain. Do not treat this test as real-world quality; use consented native-speaker heldout text for that. No device speed or keystroke savings measured. Keep benchmark separate from training.

## Quality and rights
The actual exported ranking database reproduced all 141 benchmark queries. The five SQLite schemas match v5.2. Ranking coefficients frozen from v5.2; character component remains unused. Top-3 next-word accuracy unchanged on the repeated synthetic holdout.

59 structural checks passed, including optional ranking checks. All language data remains AI-generated and linguistically unverified; core is a packaging tier, not a correctness guarantee. No new speculative suffix chains, no template expansion in this update. Existing license and copyright files are inherited drafts and do not select a downstream license. No actual keyboard testing.

## Prior integration documentation (historical v5.2 counts)
# v5.2 optional ranking data

The legacy-compatible runtime exports are unchanged in format. New optional files under `ranking/` are data only. To try the ranking: use `word_scores.score` descending, then word ascending for prefix completion. For next-word prediction, use `context_scores` for the longest matching last 1–3 words (normalized lowercase NFC), then `rank` ascending. Rows combine shorter contexts; unknown contexts should return no suggestions. For arbitrary typed suffixes, `character_probabilities` gives type-based conditional probabilities for contexts of length 0–5; `^` denotes start and `$` end. These do not certify valid words. `parameters.json` provides selected weights and results; the character component may be zero if not selected by development testing. All probabilities/counts originate in AI-generated data, not usage telemetry.

17 development sentences are separate from training and the previous 31-sentence synthetic holdout. Selected on development only; the old holdout has been reused across releases and is not a fresh independent test. The ranking is optional, not automatically applied by your keyboard. For a controlled comparison, do not replace existing weights until device/native-speaker tests. No application code.

# Kalaallisut Prediction Data v5.2 — independent AI edition

Stage 1 development release, not a validated production dictionary. 6622 word forms, 2265 inherited plus new AI sentence examples; 31 new forms and 50 new sentences. The 10,000-word and 5,000-sentence goals are not met. No Oqaasileriffik, GiellaLT or external corpus/dictionary imported in this release. Historical provenance inherited; no independent audit. No application code or API needed.

## Integration
Use `prediction.db`, `dictionary.json`, `frequency.tsv`, `words.txt`, `bigrams.json`, `trigrams.json`, and `model.tsv` as before. Runtime SQLite schema and user_version preserved. All original data formats and existing ranking semantics retained. New sentences are individually AI-authored, not speaker-validated. New counts are additive synthetic counts. Optional `fourgrams.db` and `characters.db` rebuilt. `surface_endings.tsv` contains up to 2,000 literal endings, not linguistic suffixes. No new morphology rules.

## Updated alternative corpus counts
`corpus_counts/corpus_counts.db` and grams1–4 TSV exports count occurrences only in shipped synthetic sentence examples. No inherited ranking weights added; unknown legacy tokens excluded from each affected n-gram. Punctuation separates clauses; Unicode NFC/casefold normalization. These counts are not population frequencies. This is an optional alternative dataset, not a replacement for the main runtime. Tables grams1..grams4 have columns word1..wordN and count. No inference code included.

## Repeated benchmark
`benchmark/heldout.jsonl` contains 31 unchanged v5.0 synthetic examples, excluded from this release's training set by normalized exact matching. `benchmark/results.json` defines metrics and comparison against v5.1; per-case results in TSV. Possible near-duplicates and dictionary overlap remain. Do not treat this test as real-world quality; use consented native-speaker heldout text for that. No device speed or keystroke savings measured. Keep benchmark separate from training.

## Quality and rights
58 structural checks passed, including optional ranking checks. All language data remains AI-generated and linguistically unverified; core is a packaging tier, not a correctness guarantee. No new speculative suffix chains, no template expansion in this update. Existing license and copyright files are inherited drafts and do not select a downstream license. No actual keyboard testing.

## Prior integration documentation (historical v5.1 counts)
# Kalaallisut Prediction Data v5.1 — independent AI edition

Stage 1 development release, not a validated production dictionary. 6591 word forms, 2215 inherited plus new AI sentence examples; 118 new forms and 176 new sentences. The 10,000-word and 5,000-sentence goals are not met. No Oqaasileriffik, GiellaLT or external corpus/dictionary imported in this release. Historical provenance inherited; no independent audit. No application code or API needed.

## Integration
Use `prediction.db`, `dictionary.json`, `frequency.tsv`, `words.txt`, `bigrams.json`, `trigrams.json`, and `model.tsv` as before. Runtime SQLite schema and user_version preserved. All original data formats and existing ranking semantics retained. New sentences are individually AI-authored, not speaker-validated. New counts are additive synthetic counts. Optional `fourgrams.db` and `characters.db` rebuilt. `surface_endings.tsv` contains up to 2,000 literal endings, not linguistic suffixes. No new morphology rules.

## Updated alternative corpus counts
`corpus_counts/corpus_counts.db` and grams1–4 TSV exports count occurrences only in shipped synthetic sentence examples. No inherited ranking weights added; unknown legacy tokens excluded from each affected n-gram. Punctuation separates clauses; Unicode NFC/casefold normalization. These counts are not population frequencies. This is an optional alternative dataset, not a replacement for the main runtime. Tables grams1..grams4 have columns word1..wordN and count. No inference code included.

## Repeated benchmark
`benchmark/heldout.jsonl` contains 31 unchanged v5.0 synthetic examples, excluded from this release's training set by normalized exact matching. `benchmark/results.json` defines metrics and comparison against v5.0; per-case results in TSV. Possible near-duplicates and dictionary overlap remain. Do not treat this test as real-world quality; use consented native-speaker heldout text for that. No device speed or keystroke savings measured. Keep benchmark separate from training.

## Quality and rights
47 structural checks passed. All language data remains AI-generated and linguistically unverified; core is a packaging tier, not a correctness guarantee. No new speculative suffix chains, no template expansion in this update. Existing license and copyright files are inherited drafts and do not select a downstream license. No actual keyboard testing.

## Prior integration documentation (historical v5.0 counts)
# Kalaallisut Prediction Data v5.0 — independent AI edition

Stage 1 development release, not a validated production dictionary. 6473 word forms, 2039 inherited plus new AI sentence examples; 97 new forms and 151 new sentences. The 10,000-word and 5,000-sentence goals are not met. No Oqaasileriffik, GiellaLT or external corpus/dictionary imported in this release. Historical provenance inherited; no independent audit. No application code or API needed.

## Integration
Use `prediction.db`, `dictionary.json`, `frequency.tsv`, `words.txt`, `bigrams.json`, `trigrams.json`, and `model.tsv` as before. Runtime SQLite schema and user_version preserved. All original data formats and existing ranking semantics retained. New counts are additive synthetic counts. Optional `fourgrams.db` and `characters.db` rebuilt. `surface_endings.tsv` contains up to 2,000 literal endings, not linguistic suffixes. No new morphology rules.

## New alternative corpus counts
`corpus_counts/corpus_counts.db` and grams1–4 TSV exports count occurrences only in shipped synthetic sentence examples. No inherited ranking weights added; unknown legacy tokens excluded from each affected n-gram. Punctuation separates clauses; Unicode NFC/casefold normalization. These counts are not population frequencies. This is an optional alternative dataset, not a replacement for the main runtime. Tables grams1..grams4 have columns word1..wordN and count. No inference code included.

## New benchmark
`benchmark/heldout.jsonl` contains 31 newly authored synthetic examples, excluded from this release's training set by normalized exact matching. `benchmark/results.json` defines metrics and comparison against v4.3; per-case results in TSV. Possible near-duplicates and dictionary overlap remain. Do not treat this test as real-world quality; use consented native-speaker heldout text for that. No device speed or keystroke savings measured. Keep benchmark separate from training.

## Quality and rights
47 structural checks passed. All language data remains AI-generated and linguistically unverified; core is a packaging tier, not a correctness guarantee. No new speculative suffix chains, no template expansion in this update. Existing license and copyright files are inherited drafts and do not select a downstream license. No actual keyboard testing.

## Prior integration documentation (historical v4.3 counts)
# Kalaallisut prediction data — v4.3 data-only edition

Theme: Plans and longer contexts. Added 5 words and 10 AI-authored sentences; cumulative 6376 words, 1888 sentences, 1798 bigrams, 410 trigrams, 60 four-grams.

## Choose a format
- `prediction.db`: SQLite runtime, same table schema and SQLite user_version as v1.3; updated rows. Tables `words(word,sample_weight)`, `bigrams(context,next,count)`, `trigrams(context1,context2,next,count)`, `morphology_forms(word,lemma,tag,meaning)`. Legacy research tables are empty.
- `dictionary.json`: array of objects with `word` and `sample_weight`.
- `frequency.tsv`: UTF-8, header `word` and `sample_weight`, tab separated.
- `words.txt`: one word form per line, no weights.
- `bigrams.json`: array of `{context: string, next: string, count: integer}` objects.
- `trigrams.json`: array of `{context: [string,string], next: string, count: integer}` objects.
- `model.tsv`: headerless combined data; W rows: word, weight; B rows: previous word, next word, count; T rows: two previous words, next word, count. Each row starts with the type letter; fields tab-separated.
- `morphology.json`: finite lookup paradigms; not a productive morphology engine.
- `training/`: non-template AI sentence examples and core-word provenance, optional for offline model building. Not needed at runtime.

## Prediction integration
Normalize typed text to Unicode NFC and lowercase for lookup; preserve capitalization in the keyboard display. Use a parameterized prefix search and rank by context first, then synthetic weight; show suggestions rather than silently changing words. For empty context, use word weights. For unknown context with no prefix, consider showing no suggestion rather than guessing. Example SQLite queries (bind parameters):

```sql
SELECT word, sample_weight FROM words
WHERE word LIKE ? ESCAPE '\' ORDER BY sample_weight DESC, word LIMIT 3;
SELECT next, count FROM bigrams
WHERE context = ? ORDER BY count DESC, next LIMIT 3;
SELECT next, count FROM trigrams
WHERE context1 = ? AND context2 = ? ORDER BY count DESC, next LIMIT 3;
```

For the first query, bind the escaped literal prefix followed by `%`; escape backslash, `%`, and `_` in the input. Back off from trigram to bigram, then prefix ranking. The keyboard must implement scoring, tokenization, and autocorrection if desired; data alone does not provide these functions. Do not use the word list as a comprehensive spelling validator: valid Greenlandic forms may be missing.

## Quality and rights
All data is AI-generated and unreviewed by native speakers. Weights and counts are synthetic, not actual usage statistics. No speculative experimental vocabulary or template sentences are shipped. This does not mean all core entries are correct. See inherited DATA_PROVENANCE.md, LICENSE.txt and COPYRIGHT.txt for background and draft notices. Historical file version labels refer to their original release. No public distribution license was chosen in this export.

## Optional longer context
`fourgrams.json`, `fourgrams.tsv`, `fourgrams.db`: separate four-word data. `surface_endings.tsv`: literal 3–8 character endings, not grammatical suffixes. Counts and weights inherit earlier release values plus new synthetic token/ngram occurrences, not natural usage frequencies. No new productive inflections.

## New optional character data
`characters.db`, `character_ngrams.tsv` and `prefix_characters.tsv` are independent of the existing runtime schema. Each distinct dictionary word contributes once, not weighted by synthetic frequency. Counts are not observed usage. `^` means word start and `$` means word end; do not insert markers into typed text. Normalize NFC and lowercase. `character_ngrams` includes contexts of 0–5 preceding characters, with the empty context representing the unconditional character distribution. To score a continuation, use the longest available suffix of `^` plus the typed prefix, backing off to shorter contexts when absent. These patterns can propose unfamiliar strings but cannot validate Greenlandic grammar. Do not enable open-ended generated words as autocorrection. `prefix_characters` uses the full prefix (empty prefix allowed); it returns only continuations that occur in the existing dictionary. Its count is the number of distinct dictionary forms sharing that transition. Use exact equality queries with bound parameters and rank by count descending. Treat `$` as an option to end the word. Keep the original prediction.db for whole-word ranking and context. Character data is optional and requires integration in your existing keyboard.

## Validation
31/31 structural checks passed. No native-speaker review, app integration test or measured prediction quality. No new morphological rules.
