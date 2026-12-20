WITH contexts(priority,context) AS (VALUES(1,:context3),(2,:context2),(3,:context1)),
core_candidates AS (
 SELECT word,score FROM word_scores WHERE word>=:prefix AND word<:prefix||char(1114111) AND substr(word,1,length(:prefix))=:prefix AND length(:prefix)>0),
chosen AS (SELECT min(priority) AS priority FROM contexts JOIN context_completion_bonus b USING(context) JOIN core_candidates USING(word) WHERE contexts.context<>''),
core_bonus AS (SELECT b.word,b.bonus FROM contexts JOIN chosen USING(priority) JOIN context_completion_bonus b USING(context)),
context_evidence AS (SELECT cc.word,max(0.4+0.1*min(cc.synthetic_count,3)+0.1*(4-ctx.priority)) AS bonus FROM contexts ctx JOIN context_counts cc ON cc.context=ctx.context WHERE ctx.context<>'' AND cc.synthetic_count>0 AND cc.word>=:prefix AND cc.word<:prefix||char(1114111) GROUP BY cc.word),
core_ranked AS (SELECT a.word, a.score+coalesce(b.bonus,0)+CASE WHEN length(:prefix)>=4 AND e.word IS NOT NULL THEN e.evidence_bonus+coalesce(x.bonus,0) ELSE 0.0 END AS final_score,0 AS tier FROM core_candidates a LEFT JOIN core_bonus b USING(word) LEFT JOIN long_word_evidence_v22 e ON e.word=a.word AND e.tier=0 LEFT JOIN context_evidence x USING(word)),
core_top AS (SELECT word,final_score,tier,row_number() OVER (ORDER BY final_score DESC,word) AS slot FROM core_ranked ORDER BY final_score DESC,word LIMIT 3)
SELECT word,final_score,tier FROM core_top ORDER BY slot;
