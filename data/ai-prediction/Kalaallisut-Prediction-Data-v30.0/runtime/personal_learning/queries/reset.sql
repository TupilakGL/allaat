PRAGMA secure_delete=ON; BEGIN IMMEDIATE; DELETE FROM corrections; DELETE FROM contexts; DELETE FROM phrases; DELETE FROM words; UPDATE settings SET enabled=0,paused=0 WHERE id=1; COMMIT; VACUUM;
