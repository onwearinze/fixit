ALTER TABLE private.fixit_reward_activity_events
  DROP CONSTRAINT IF EXISTS fixit_reward_activity_events_activity_type_check;

ALTER TABLE private.fixit_reward_activity_events
  ADD CONSTRAINT fixit_reward_activity_events_activity_type_check
  CHECK (activity_type = ANY (ARRAY[
    'main_daily_claim',
    'report_vote',
    'poll_vote',
    'referral_registration',
    'share_report',
    'share_poll',
    'referred_user_verified',
    'daily_civic_tasks_3_of_3'
  ]::text[]));

CREATE OR REPLACE FUNCTION public.record_daily_civic_task_proof(
  p_task_key text,
  p_proof_ref text DEFAULT ''::text,
  p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_day date := private.fixit_wat_date();
  v_points integer;
  v_ref text := coalesce(p_proof_ref,'');
  v_started timestamptz;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Sign in to complete this task.';
  END IF;

  IF p_task_key IS NULL OR p_task_key NOT IN (
    'open_impact_tracker',
    'view_state_leaderboard',
    'read_verified_report',
    'read_report_status_history',
    'filter_explore_category',
    'read_poll_scope',
    'view_voted_poll_results',
    'ask_fix_question',
    'read_privacy_policy',
    'read_evidence_upload_guide',
    'review_points_activity',
    'visit_about_page',
    'open_explore',
    'visit_complete_guide'
  ) THEN
    RAISE EXCEPTION 'Unsupported task proof.';
  END IF;

  IF length(v_ref)>256 OR octet_length(coalesce(p_details::text,''))>2000 THEN
    RAISE EXCEPTION 'Task proof is too large.';
  END IF;

  IF NOT (p_task_key=ANY(private.fixit_get_daily_civic_task_set(v_day))) THEN
    RAISE EXCEPTION 'This task is not assigned today.';
  END IF;

  IF p_task_key='read_verified_report'
     AND NOT EXISTS (
       SELECT 1 FROM public.needs n
       WHERE n.id::text=v_ref AND n.status::text IN ('verified','verified_qualified')
     ) THEN
    IF v_ref='fallback:verified-report-guide'
       AND NOT EXISTS (
         SELECT 1 FROM public.needs n
         WHERE n.status::text IN ('verified','verified_qualified')
       ) THEN
      NULL;
    ELSE
      RAISE EXCEPTION 'Choose a verified report to review.';
    END IF;
  END IF;

  IF p_task_key='read_report_status_history'
     AND NOT EXISTS (SELECT 1 FROM public.needs n WHERE n.id::text=v_ref) THEN
    IF v_ref='fallback:report-status-guide' AND NOT EXISTS (SELECT 1 FROM public.needs) THEN
      NULL;
    ELSE
      RAISE EXCEPTION 'Choose an existing report.';
    END IF;
  END IF;

  IF p_task_key='read_poll_scope'
     AND NOT EXISTS (
       SELECT 1 FROM public.voting_polls q
       WHERE q.id::text=v_ref AND q.status='published'
     ) THEN
    IF v_ref='fallback:poll-scope-guide'
       AND NOT EXISTS (SELECT 1 FROM public.voting_polls q WHERE q.status='published') THEN
      NULL;
    ELSE
      RAISE EXCEPTION 'Choose a published poll.';
    END IF;
  END IF;

  IF p_task_key='view_voted_poll_results' THEN
    SELECT b.poll_id::text INTO v_ref
    FROM public.voting_ballots b
    WHERE b.user_id=v_user AND (v_ref='' OR b.poll_id::text=v_ref)
    ORDER BY b.created_at DESC LIMIT 1;
    IF v_ref IS NULL OR v_ref='' THEN
      IF NOT EXISTS (SELECT 1 FROM public.voting_ballots b WHERE b.user_id=v_user) THEN
        v_ref:='fallback:poll-results-guide';
      ELSE
        RAISE EXCEPTION 'You must have voted in an eligible poll.';
      END IF;
    END IF;
  END IF;

  IF p_task_key='filter_explore_category'
     AND v_ref NOT IN (
       'Water & Sanitation','Education','Healthcare','Roads & Transportation',
       'Electricity & Energy','Agriculture','Environment & Waste',
       'Community Infrastructure','Skills & Employment','Economic Empowerment',
       'Social Welfare','Public Safety Infrastructure','Sports & Recreation','Other'
     ) THEN
    RAISE EXCEPTION 'Choose a valid Explore category.';
  END IF;

  IF p_task_key='view_state_leaderboard'
     AND NOT EXISTS (
       SELECT 1 FROM public.profiles pr
       WHERE pr.id=v_user AND pr.locality_verified IS TRUE
         AND nullif(trim(pr.state),'') IS NOT NULL
     ) THEN
    v_ref:='fallback:national-leaderboard';
  END IF;

  IF p_task_key='ask_fix_question'
     AND length(coalesce(p_details->>'question','')) NOT BETWEEN 5 AND 500 THEN
    RAISE EXCEPTION 'Ask a FixIt question between 5 and 500 characters.';
  END IF;

  INSERT INTO private.fixit_daily_task_proofs(
    user_id,local_date,task_key,proof_ref,details
  )
  VALUES(v_user,v_day,p_task_key,v_ref,coalesce(p_details,'{}'::jsonb))
  ON CONFLICT(user_id,local_date,task_key,proof_ref) DO NOTHING;

  SELECT started_at INTO v_started
  FROM private.fixit_daily_task_proofs
  WHERE user_id=v_user AND local_date=v_day
    AND task_key=p_task_key AND proof_ref=v_ref;

  IF v_started IS NULL OR now()-v_started<interval '8 seconds' THEN
    RETURN 0;
  END IF;

  UPDATE private.fixit_daily_task_proofs
  SET verified_at=coalesce(verified_at,now())
  WHERE user_id=v_user AND local_date=v_day
    AND task_key=p_task_key AND proof_ref=v_ref;

  v_points:=private.fixit_complete_daily_civic_task(v_user,p_task_key,NULL);
  RETURN v_points;
END;
$function$;

GRANT EXECUTE ON FUNCTION public.record_daily_civic_task_proof(text,text,jsonb) TO authenticated;
