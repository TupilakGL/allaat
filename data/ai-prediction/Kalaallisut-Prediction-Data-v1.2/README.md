# Kalaallisut prediction data — v1.2 data-only edition

This release extends the previous independent v1.1 data-only edition with 238 additional AI-selected word forms and 166 individually authored AI sentence examples. No keyboard UI, app project, native engine or executable is included. No external language data was imported in this release; earlier provenance is inherited, not independently audited.

## Choose a format
- `prediction.db`: SQLite runtime, same table schema and SQLite user_version as v1.1; updated rows. Tables `words(word,sample_weight)`, `bigrams(context,next,count)`, `trigrams(context1,context2,next,count)`, `morphology_forms(word,lemma,tag,meaning)`. Legacy research tables are empty.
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

## Export checks
24 automated consistency and regression checks passed; see VALIDATION.json. New examples and words are separately listed in training/v1.2_new_* for review. This verifies data consistency, not linguistic accuracy or behavior in your keyboard app.
