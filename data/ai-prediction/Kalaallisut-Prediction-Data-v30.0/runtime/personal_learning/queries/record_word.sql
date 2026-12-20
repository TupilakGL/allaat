INSERT INTO words(word,added,typed,accepted,rejected,last_day)
SELECT :word,(:event='add'),(:event='typed'),(:event='accept'),(:event='reject'),:day
WHERE EXISTS(SELECT 1 FROM settings WHERE id=1 AND enabled=1 AND paused=0) AND :allow=1 AND :event IN ('add','typed','accept','reject') AND length(:word) BETWEEN 2 AND 64 AND :word NOT GLOB '*[^a-z]*' AND :day>=0
AND (:event='add' OR :known=1 OR EXISTS(SELECT 1 FROM words WHERE word=:word AND added=1))
ON CONFLICT(word) DO UPDATE SET added=max(added,excluded.added), typed=min(100,typed+excluded.typed),accepted=min(100,accepted+excluded.accepted),rejected=min(100,rejected+excluded.rejected),last_day=max(last_day,excluded.last_day);
