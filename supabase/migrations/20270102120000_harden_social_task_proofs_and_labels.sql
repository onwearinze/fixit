BEGIN;

-- Social follow proof is now a two-step server-timed process:
-- 1. Record the opening of the official page.
-- 2. Accept confirmation only after 10 database-clock seconds.

CREATE OR REPLACE FUNCTION public.record_daily_civic_task_proof(
  p_task_key text,
  p_proof_ref text DEFAULT '',
  p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $$
DECLARE
  u uuid := auth.uid();
  d date := private.fixit_wat_date();
  action_name text := coalesce(p_details->>'action','');
  started timestamptz;
  stored_action text;
BEGIN
  IF u IS NULL THEN
    RAISE EXCEPTION 'Sign in to complete this task.';
  END IF;

  IF p_task_key NOT IN ('follow_fixit_facebook','follow_fixit_x') THEN
    RETURN public.record_daily_civic_task_proof_legacy(
      p_task_key,p_proof_ref,p_details
    );
  END IF;

  IF NOT (p_task_key = ANY(private.fixit_get_daily_civic_task_set(d))) THEN
    RAISE EXCEPTION 'This task is not assigned today.';
  END IF;

  IF p_proof_ref <> p_task_key THEN
    RAISE EXCEPTION 'Invalid social task reference.';
  END IF;

  IF action_name = 'opened' THEN
    INSERT INTO private.fixit_daily_task_proofs(
      user_id,local_date,task_key,proof_ref,details,started_at
    )
    VALUES (
      u,d,p_task_key,p_task_key,
      jsonb_build_object('action','opened'),
      now()
    )
    ON CONFLICT(user_id,local_date,task_key,proof_ref)
    DO NOTHING;

    RETURN 0;
  END IF;

  IF action_name <> 'confirm' THEN
    RAISE EXCEPTION 'Open the official FixIt page before confirming.';
  END IF;

  SELECT started_at,details->>'action'
  INTO started,stored_action
  FROM private.fixit_daily_task_proofs
  WHERE user_id=u
    AND local_date=d
    AND task_key=p_task_key
    AND proof_ref=p_task_key
  FOR UPDATE;

  IF started IS NULL OR stored_action <> 'opened' THEN
    RAISE EXCEPTION 'Open the official page first.';
  END IF;

  IF now() - started < interval '10 seconds' THEN
    RAISE EXCEPTION 'Please wait at least 10 seconds after opening the page.';
  END IF;

  UPDATE private.fixit_daily_task_proofs
  SET details=jsonb_build_object(
        'action','confirmed',
        'wait_seconds',10
      ),
      verified_at=coalesce(verified_at,now())
  WHERE user_id=u
    AND local_date=d
    AND task_key=p_task_key
    AND proof_ref=p_task_key;

  RETURN private.fixit_complete_daily_civic_task(u,p_task_key,NULL);
END;
$$;

REVOKE ALL ON FUNCTION public.record_daily_civic_task_proof(text,text,jsonb)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.record_daily_civic_task_proof(text,text,jsonb)
TO authenticated;

-- Extend the existing reward-progress response without replacing its
-- existing task logic or existing task labels.

DO $$
DECLARE
  v_definition text;
  v_updated text;
BEGIN
  SELECT pg_get_functiondef(
    'public.get_my_reward_progress()'::regprocedure
  )
  INTO v_definition;

  v_updated := replace(
    v_definition,
    'ELSE ''Daily Civic Task'' END',
    $titles$WHEN 'join_fixit_arena' THEN 'Join FixIt Arena'
        WHEN 'play_daily_challenge' THEN 'Play Daily Challenge'
        WHEN 'challenge_a_friend' THEN 'Challenge a Friend'
        WHEN 'score_ten_daily' THEN 'Score 10+ in Daily'
        WHEN 'score_ten_friends' THEN 'Score 10+ with Friends'
        WHEN 'win_friends_challenge' THEN 'Win Friends Challenge'
        WHEN 'follow_fixit_facebook' THEN 'Follow FixIt on Facebook'
        WHEN 'follow_fixit_x' THEN 'Follow FixIt on X'
        WHEN 'finish_daily_under_8m' THEN 'Finish Daily under 8 min'
        ELSE 'Daily Civic Task' END$titles$
  );

  IF v_updated = v_definition THEN
    RAISE EXCEPTION 'Could not locate task title CASE in get_my_reward_progress.';
  END IF;

  v_definition := v_updated;

  v_updated := replace(
    v_definition,
    'ELSE '''' END',
    $descriptions$WHEN 'join_fixit_arena' THEN 'Join FixIt Arena. Joining is optional.'
        WHEN 'play_daily_challenge' THEN 'Complete a Daily Challenge during today’s WAT challenge window.'
        WHEN 'challenge_a_friend' THEN 'Start a Friends Challenge. You do not need to finish it.'
        WHEN 'score_ten_daily' THEN 'Score at least 10 points in your permitted Daily Challenge attempt.'
        WHEN 'score_ten_friends' THEN 'Score at least 10 points in a Friends Challenge. Multiple attempts can qualify.'
        WHEN 'win_friends_challenge' THEN 'Win a completed Friends Challenge.'
        WHEN 'follow_fixit_facebook' THEN 'Open FixIt’s official Facebook page, wait at least 10 seconds, then confirm in FixIt.'
        WHEN 'follow_fixit_x' THEN 'Open FixIt’s official X page, wait at least 10 seconds, then confirm in FixIt.'
        WHEN 'finish_daily_under_8m' THEN 'Complete the Daily Challenge in less than eight minutes.'
        ELSE '' END$descriptions$
  );

  IF v_updated = v_definition THEN
    RAISE EXCEPTION 'Could not locate task description CASE in get_my_reward_progress.';
  END IF;

  EXECUTE v_updated;
END;
$$;

COMMIT;
