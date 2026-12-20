# v5.3 ranking

Ranking derived solely from inherited AI data and new AI sentences. No external language data imported. Separate development examples excluded from training. Character probabilities use dictionary type counts.

# v5.3 update

Only the v5.2 package and new AI-authored sentences were directly used. No external dictionary, corpus, Oqaasileriffik or GiellaLT data was imported. New word forms are extracted from examples; no combinatorial inflections added. Counts are synthetic and not validated by a native speaker. Holdout is separate and exact-normalized duplicates excluded. No claims about original model training sources are made.

# v5.2 ranking

Ranking derived solely from inherited AI data and new AI sentences. No external language data imported. Separate development examples excluded from training. Character probabilities use dictionary type counts.

# v5.2 update

Only the v5.1 package and new AI-authored sentences were directly used. No external dictionary, corpus, Oqaasileriffik or GiellaLT data was imported. New word forms are extracted from examples; no combinatorial inflections added. Counts are synthetic and not validated by a native speaker. Holdout is separate and exact-normalized duplicates excluded. No claims about original model training sources are made.

# v5.1 update

Only the v5.0 package and new AI-authored sentences were directly used. No external dictionary, corpus, Oqaasileriffik or GiellaLT data was imported. New word forms are extracted from examples; no combinatorial inflections added. Counts are synthetic and not validated by a native speaker. Holdout is separate and exact-normalized duplicates excluded. No claims about original model training sources are made.

# v5.0 update

Only the v4.3 package and new AI-authored sentences were directly used. No external dictionary, corpus, Oqaasileriffik or GiellaLT data was imported. New word forms are extracted from examples; no combinatorial inflections added. Counts are synthetic and not validated by a native speaker. Holdout is separate and exact-normalized duplicates excluded. No claims about original model training sources are made.

# v1.3 data-only update

Only v1.2 and new AI-authored data were directly used. No external language data, Oqaasileriffik, GiellaLT, external dictionaries or APIs were imported. Existing synthetic weights are incremented by new example occurrences; new standalone words get weight 1. Bigrams/trigrams are additive; four-grams are independently derived from the shipped examples, with punctuation boundaries and vocabulary filtering. Surface ending counts are literal string statistics. Historical provenance is inherited, not independently audited. All vocabulary remains linguistically unverified.

# v1.2 data-only update

This release directly imports only the v1.1 data-only package and new AI-authored word forms and individually authored sentence examples. No external corpus, dictionary, Oqaasileriffik or GiellaLT resource was accessed. New synthetic weights and n-grams use the new sentence examples; punctuation splits clauses. Existing weights and morphology are retained except for additive count updates. No native-speaker validation was performed. Historical provenance is inherited, not independently audited.

# v1.1 data-only update

This release directly imports only the previous v1.0 data-only package and new AI-authored words and examples. New sentence counts are added to inherited synthetic weights and n-grams; punctuation separates clauses for new n-grams. No Oqaasileriffik, GiellaLT, external dictionary, corpus or API was accessed for this update. All new and inherited data remains unverified; historical provenance is not independently audited. No additional morphology rules were created. The following historical notice is retained for context.

# Data provenance — v1.0.0

## Origin and scope
This is an independent AI-generated prototype for Kalaallisut (kl-GL), built
from the v0.9 ZIP and new AI-authored word lists and sentence examples. No Oqaasileriffik or GiellaLT data, external dictionaries,
corpora, or language APIs were directly imported for this release. The full
training history of the generating model is unknown; independent creation at
package-build time is not a guarantee of absence of overlap with other data.

The build uses Python's standard library. The legal references below are not
language training sources. The historical provenance of previous releases is
inherited from their accompanying records, not independently audited.

## Dataset tiers
- `core_ai`: AI-selected word forms; still unreviewed by native speakers.
- `experimental_generated`: inherited speculative combinations, potentially
  invalid. Never enable these by default or count them as verified words.
- Default sentence context uses non-template AI examples only; template
  examples are retained in the research archive for provenance, not used in
  normal ranking. The frequency weights are synthetic, not corpus statistics.
- Morphology is exact finite lookup. Surface continuations are not suffix
  segmentation and do not implement productive Greenlandic grammar.

See `word_provenance.tsv`, `sentences.jsonl`, `manifest.json`, and the generation
folders for record-level metadata and reproducible data transformations.
The mobile runtime export contains the core words, default n-grams and finite
morphology tables only; the experimental, all-training and sentence tables
are deliberately empty. No user typing history is shipped.

## Suggested app notice (adapt to actual integration)
Kalaallisut predictions use AI-generated, independently compiled language data.
Suggestions may be inaccurate. Predictions run locally on your device if the
app uses the bundled offline engine. Personal learning is optional and local
when implemented using the reference profile. No direct integration with
Oqaasileriffik or OpenAI services is required by the reference engine.

## Legal and release review
OpenAI's terms address ownership of output, subject to applicable law, and
prohibit misrepresenting output as human-generated or using it to develop
competing models. Review the applicable terms before commercial use. This
package is not a legal determination of your proposed use or a third-party
rights clearance. Copyright and exclusivity may vary by jurisdiction.
Official references checked 2026-12-07:
- https://openai.com/policies/terms-of-use/
- https://openai.com/policies/eu-terms-of-use/

## v1.4–v2.3 cumulative update
New material is individually AI-authored, deduplicated against prior examples, with some uncertain drafts omitted. All retained data remains linguistically unverified. New word forms are tokens in retained new sentences; no automatic suffix generation. Prior weights plus new synthetic counts; no external imports during these ten updates. See RELEASE_HISTORY.tsv and record-level training files. Existing draft licensing notices are unchanged.

## v2.4–v3.3 cumulative update
New material is individually AI-authored, deduplicated against prior examples, with some uncertain drafts omitted. All retained data remains linguistically unverified. New word forms are tokens in retained new sentences; no automatic suffix generation. Prior weights plus new synthetic counts; no external imports during these ten updates. See RELEASE_HISTORY.tsv and record-level training files. Existing draft licensing notices are unchanged.

## v3.4–v4.3 cumulative update
Individually AI-authored examples, deduplicated by normalized token sequence. New words are observed tokens in new synthetic examples, not automatically generated suffix chains. Character counts derive from distinct core dictionary forms; no external resources directly imported. Inherited language data remains unverified. Existing draft licensing notices are unchanged.
