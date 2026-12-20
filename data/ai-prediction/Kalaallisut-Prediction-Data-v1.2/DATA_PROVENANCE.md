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
