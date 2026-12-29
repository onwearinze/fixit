-- Manual transactional acceptance tests; run in a disposable test project after migration.
BEGIN;
DO $$ DECLARE cfg record; d date; a text[]; b text[]; all_seen text[] := ARRAY[]::text[]; i integer; BEGIN
 SELECT effective_from INTO cfg FROM private.fixit_daily_task_rotation_config WHERE singleton;
 FOR i IN 0..9 LOOP
   d:=cfg.effective_from+i; a:=private.fixit_get_daily_civic_task_set(d);
   IF cardinality(a)<>3 THEN RAISE EXCEPTION 'Each day must have three tasks'; END IF;
   IF EXISTS(SELECT 1 FROM unnest(a) x GROUP BY x HAVING count(*)>1) THEN RAISE EXCEPTION 'Duplicate within day'; END IF;
   all_seen:=all_seen||a;
 END LOOP;
 IF cardinality(all_seen)<>30 OR (SELECT count(DISTINCT x) FROM unnest(all_seen) x)<>30 THEN RAISE EXCEPTION 'Ten-day cycle must contain all 30 tasks exactly once'; END IF;
 IF NOT EXISTS(SELECT 1 FROM private.fixit_daily_task_rotation_cycles WHERE cycle_start=cfg.effective_from) THEN RAISE EXCEPTION 'Cycle order must be persisted'; END IF;
 IF (SELECT cardinality(task_order) FROM private.fixit_daily_task_rotation_cycles WHERE cycle_start=cfg.effective_from)<>30 THEN RAISE EXCEPTION 'Cycle must store 30 tasks'; END IF;
 IF private.fixit_wat_date() <> (now() AT TIME ZONE 'Africa/Lagos')::date THEN RAISE EXCEPTION 'WAT date mismatch'; END IF;
 IF has_table_privilege('authenticated','private.fixit_civic_safety_questions','SELECT') OR has_table_privilege('authenticated','private.fixit_civic_safety_attempts','SELECT') OR has_table_privilege('authenticated','private.fixit_civic_safety_responses','SELECT') THEN RAISE EXCEPTION 'Private quiz tables must not be directly readable'; END IF;
 IF has_function_privilege('anon','public.start_civic_safety_quiz()','EXECUTE') OR has_function_privilege('anon','public.answer_civic_safety_quiz(uuid,uuid,smallint)','EXECUTE') THEN RAISE EXCEPTION 'Anonymous quiz execution must be denied'; END IF;
END $$;
ROLLBACK;

-- Duplicate-claim and direct API abuse tests require authenticated test JWTs:
-- 1) Call record_daily_civic_task_proof twice for the same task; second call must award 0.
-- 2) Call with a task not in today's set; must raise exception.
-- 3) Call start_civic_safety_quiz as anon; must be denied.
-- 4) Submit an answer index outside 0..3; must be rejected.
-- 5) Attempt to SELECT private question/attempt/response tables as authenticated; denied.
-- 6) Attempt to submit a client score or correct answer; no such RPC parameters exist.
