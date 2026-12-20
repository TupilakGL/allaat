-- v20: scores are embedded in prediction_v20.db; no ATTACH required.
WITH candidates AS (WITH contexts(priority,context) AS (VALUES(1,:context3),(2,:context2),(3,:context1)),
core_candidates AS (SELECT word,score FROM word_scores WHERE substr(word,1,length(:prefix))=:prefix AND length(:prefix)>0),
chosen AS (SELECT min(priority) AS priority FROM contexts JOIN context_completion_bonus b USING(context) JOIN core_candidates USING(word) WHERE contexts.context<>''),
core_bonus AS (SELECT b.word,b.bonus FROM contexts JOIN chosen USING(priority) JOIN context_completion_bonus b USING(context)),
opt_candidates AS (SELECT word,score FROM optional_words WHERE 0 AND length(:prefix)>=4 AND substr(word,1,length(:prefix))=:prefix),
opt_chosen AS (SELECT min(priority) AS priority FROM contexts JOIN optional_context_bonus b USING(context) JOIN opt_candidates USING(word) WHERE contexts.context<>''),
opt_bonus AS (SELECT b.word,b.bonus FROM contexts JOIN opt_chosen USING(priority) JOIN optional_context_bonus b USING(context)),
combined AS (SELECT a.word,a.score+coalesce(b.bonus,0) AS score,0 AS tier FROM core_candidates a LEFT JOIN core_bonus b USING(word) UNION ALL SELECT a.word,a.score+coalesce(b.bonus,0),1 FROM opt_candidates a LEFT JOIN opt_bonus b USING(word)),
ranked AS (SELECT word,tier,score+CASE WHEN 1 OR NOT EXISTS(SELECT 1 FROM subject_hints WHERE pronoun=:last_word) OR NOT EXISTS(SELECT 1 FROM word_features f WHERE f.word=combined.word) THEN 0.0 WHEN EXISTS(SELECT 1 FROM word_features f JOIN subject_hints h USING(feature) WHERE f.word=combined.word AND h.pronoun=:last_word) THEN 0.35 ELSE -0.35 END AS final_score FROM combined)
SELECT word,final_score,tier FROM ranked ORDER BY tier,final_score DESC,word),
scored AS (SELECT word, final_score AS base_score, tier,
 COALESCE((SELECT score FROM main.transformer_scores s WHERE s.word=c.word AND s.context=:context3 AND :context3<>''),
 (SELECT score FROM main.transformer_scores s WHERE s.word=c.word AND s.context=:context2 AND :context2<>''),
 (SELECT score FROM main.transformer_scores s WHERE s.word=c.word AND s.context=:context1 AND :context1<>''),
 (SELECT score FROM main.transformer_scores s WHERE s.word=c.word AND s.context='')) AS neural_score FROM candidates c),
flag AS (SELECT count(*)=count(neural_score) AS all_scored FROM scored)
SELECT word, base_score + CASE WHEN all_scored THEN 0.25*neural_score ELSE 0 END AS final_score,tier
FROM scored CROSS JOIN flag ORDER BY tier,final_score DESC,word LIMIT 3;
