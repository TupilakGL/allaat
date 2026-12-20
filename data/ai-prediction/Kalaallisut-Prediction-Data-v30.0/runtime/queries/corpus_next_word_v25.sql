WITH wanted(context,context_length) AS (VALUES (:context3,3),(:context2,2),(:context1,1)), eligible AS (
 SELECT n.* FROM wanted w JOIN next_counts_v25 n USING(context,context_length)
 WHERE :enabled=1 AND w.context<>'' AND :prefix NOT GLOB '*[^a-z]*' AND substr(n.word,1,length(:prefix))=:prefix
 AND NOT EXISTS(SELECT 1 FROM word_validation v WHERE v.word=n.word AND v.review_status='rejected')
), chosen AS (SELECT max(context_length) AS depth FROM eligible)
SELECT word,support,context_length FROM eligible JOIN chosen ON context_length=depth ORDER BY support DESC,word LIMIT 3;
