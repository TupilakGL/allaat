SELECT f.word,max(f.synthetic_count) AS synthetic_count,group_concat(DISTINCT s.family) AS chain_families
FROM chain_forms_v23 f JOIN suffix_chains_v23 s USING(chain_id) JOIN chain_endings_v23 e USING(ending_id)
WHERE :include_unreviewed=1 AND length(:prefix)>=5 AND f.word>=:prefix AND f.word<:prefix||char(1114111) AND substr(f.word,1,length(:prefix))=:prefix
AND f.benchmark_quarantine=0 AND f.in_core=0
AND f.review_status IN ('unreviewed','accepted') AND s.review_status IN ('unreviewed','accepted') AND e.review_status IN ('unreviewed','accepted')
AND NOT EXISTS(SELECT 1 FROM word_validation z WHERE z.word=f.word AND z.review_status IN ('rejected','needs_context'))
AND NOT EXISTS(SELECT 1 FROM vocabulary_candidates_v21 z WHERE z.word=f.word AND z.review_status IN ('rejected','needs_context'))
AND NOT EXISTS(SELECT 1 FROM optional_words z WHERE z.word=f.word AND z.review_status IN ('rejected','needs_context'))
AND NOT EXISTS(SELECT 1 FROM generated_words z WHERE z.word=f.word AND z.review_status IN ('rejected','needs_context'))
GROUP BY f.word ORDER BY synthetic_count DESC,f.word LIMIT 3;
