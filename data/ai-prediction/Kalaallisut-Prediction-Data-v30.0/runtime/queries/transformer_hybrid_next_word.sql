-- v20: scores are embedded in prediction_v20.db; no ATTACH required.
WITH candidates AS (WITH contexts(priority,context) AS (VALUES(1,:context3),(2,:context2),(3,:context1)), chosen AS (SELECT min(priority) AS priority FROM contexts JOIN context_scores USING(context) WHERE contexts.context<>'') SELECT word,score,0 AS tier FROM contexts JOIN chosen USING(priority) JOIN context_scores USING(context) ORDER BY score DESC,word),
scored AS (SELECT word, score AS base_score, tier,
 COALESCE((SELECT score FROM main.transformer_scores s WHERE s.word=c.word AND s.context=:context3 AND :context3<>''),
 (SELECT score FROM main.transformer_scores s WHERE s.word=c.word AND s.context=:context2 AND :context2<>''),
 (SELECT score FROM main.transformer_scores s WHERE s.word=c.word AND s.context=:context1 AND :context1<>''),
 (SELECT score FROM main.transformer_scores s WHERE s.word=c.word AND s.context='')) AS neural_score FROM candidates c),
flag AS (SELECT count(*)=count(neural_score) AS all_scored FROM scored)
SELECT word, base_score + CASE WHEN all_scored THEN 0.25*neural_score ELSE 0 END AS final_score,tier
FROM scored CROSS JOIN flag ORDER BY tier,final_score DESC,word LIMIT 3;
