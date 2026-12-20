-- Bind NFC lowercase :token and normalized contexts (empty strings when absent).
-- :enabled=1 and :committed=1 only for an explicit correction request on a completed token.
-- No automatic replacement; call baseline completion separately.
WITH guard AS (
 SELECT 1 AS ok WHERE :enabled=1 AND :committed=1
 AND length(:token) BETWEEN 4 AND 49 AND :token NOT GLOB '*[^a-z]*'
 AND NOT EXISTS(SELECT 1 FROM spelling_protected_v24 WHERE word >= :token AND word < :token || char(1114111))
), candidates AS (
 SELECT s.word,s.cost,s.edit_kind,w.score FROM guard CROSS JOIN spelling.spelling_candidates_v24 s JOIN word_scores w USING(word)
 WHERE s.typed=:token AND NOT EXISTS(SELECT 1 FROM word_validation v WHERE v.word=s.word AND v.review_status='rejected')
), contexts(priority,context) AS (VALUES(1,:context3),(2,:context2),(3,:context1)),
 chosen AS (SELECT min(priority) AS priority FROM contexts JOIN context_completion_bonus b USING(context) JOIN candidates USING(word) WHERE contexts.context<>''),
 bonuses AS (SELECT b.word,min(1.5,b.bonus) AS bonus FROM contexts JOIN chosen USING(priority) JOIN context_completion_bonus b USING(context))
SELECT a.word,a.edit_kind,a.cost, (0.25*a.score - 2.0*a.cost + coalesce(b.bonus,0) + CASE WHEN EXISTS(SELECT 1 FROM word_features f JOIN subject_hints h USING(feature) WHERE f.word=a.word AND h.pronoun=:last_word) THEN 0.3 ELSE 0 END) AS correction_score
FROM candidates a LEFT JOIN bonuses b USING(word) ORDER BY correction_score DESC,a.cost,a.word LIMIT 3;
