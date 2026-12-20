WITH wanted(kind,context,context_length) AS (
 VALUES ('context',:context3,3),('context',:context2,2),('context',:context1,1),('start','',0)
), eligible AS (
 SELECT p.* FROM wanted w JOIN phrase_scores_v25 p USING(kind,context,context_length)
 WHERE :enabled=1 AND :prefix NOT GLOB '*[^a-z]*' AND (:sentence_only=0 OR p.terminal_support>0)
 AND ((w.kind='context' AND w.context<>'') OR (w.kind='start' AND :context1='' AND length(:prefix)>=2))
 AND substr(p.phrase,1,length(:prefix))=:prefix
 AND NOT EXISTS (SELECT 1 FROM phrase_tokens_v25 t JOIN word_validation v ON t.word=v.word WHERE t.phrase=p.phrase AND v.review_status='rejected')
), chosen AS (SELECT max(context_length) AS depth FROM eligible)
SELECT phrase,word_count,support,terminal_support,context_length FROM eligible JOIN chosen ON context_length=depth
ORDER BY CASE WHEN :sentence_only=1 THEN terminal_support ELSE support END DESC, terminal_support DESC,word_count DESC,phrase LIMIT 3;
