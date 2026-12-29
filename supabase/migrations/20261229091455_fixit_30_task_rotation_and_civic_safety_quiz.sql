-- FixIt 9ja: 30-task deterministic WAT rotation and private Civic Safety Quiz.
-- Additive release migration. Existing task history, points and streaks are preserved.
BEGIN;

CREATE TABLE IF NOT EXISTS private.fixit_daily_task_rotation_config (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  effective_from date NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS private.fixit_daily_task_rotation_cycles (
  cycle_start date PRIMARY KEY,
  task_order text[] NOT NULL CHECK (cardinality(task_order)=30),
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE private.fixit_daily_task_rotation_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fixit_daily_task_rotation_cycles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.fixit_daily_task_rotation_config,private.fixit_daily_task_rotation_cycles FROM PUBLIC,anon,authenticated,service_role;

INSERT INTO private.fixit_daily_task_rotation_config(singleton,effective_from)
SELECT true,(now() AT TIME ZONE 'Africa/Lagos')::date + 1
WHERE NOT EXISTS (SELECT 1 FROM private.fixit_daily_task_rotation_config WHERE singleton=true);

-- Replace only pre-generated future selections at/after the cutover; historical
-- selections and all user completion/ledger records remain untouched.
DELETE FROM private.fixit_daily_civic_task_sets
WHERE local_date >= (SELECT effective_from FROM private.fixit_daily_task_rotation_config WHERE singleton=true);

ALTER TABLE private.fixit_daily_civic_task_completions
  DROP CONSTRAINT IF EXISTS fixit_daily_civic_task_completions_task_key_check;
ALTER TABLE private.fixit_daily_civic_task_completions
  ADD CONSTRAINT fixit_daily_civic_task_completions_task_key_check CHECK (task_key IN ('referral_registration','support_or_challenge_report','share_report','share_poll','maintain_main_streak','maintain_power_streak','referred_user_locality_verification','visit_about_page','add_profile_image','enable_push_notifications','open_explore','enable_two_factor_auth','watch_video_guide','visit_complete_guide','get_locality_verified','update_gender','add_date_of_birth','vote_in_poll','open_impact_tracker','view_state_leaderboard','read_verified_report','read_report_status_history','filter_explore_category','read_poll_scope','view_voted_poll_results','ask_fix_question','read_privacy_policy','read_evidence_upload_guide','review_points_activity','civic_safety_quiz'));

ALTER TABLE private.fixit_daily_task_proofs ADD COLUMN IF NOT EXISTS started_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE private.fixit_daily_task_proofs ADD COLUMN IF NOT EXISTS verified_at timestamptz;
ALTER TABLE private.fixit_daily_task_proofs
  DROP CONSTRAINT IF EXISTS fixit_daily_task_proofs_task_key_check;
ALTER TABLE private.fixit_daily_task_proofs
  ADD CONSTRAINT fixit_daily_task_proofs_task_key_check CHECK (task_key IN ('visit_about_page','open_explore','visit_complete_guide','watch_video_guide','open_impact_tracker','view_state_leaderboard','read_verified_report','read_report_status_history','filter_explore_category','read_poll_scope','view_voted_poll_results','ask_fix_question','read_privacy_policy','read_evidence_upload_guide','review_points_activity','civic_safety_quiz'));

CREATE TABLE IF NOT EXISTS private.fixit_civic_safety_questions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  topic text NOT NULL CHECK (topic IN ('safe_evidence','support_challenge','verification','account_security','mock_polls')),
  question text NOT NULL,
  options jsonb NOT NULL CHECK (jsonb_typeof(options)='array' AND jsonb_array_length(options)=4),
  correct_option smallint NOT NULL CHECK (correct_option BETWEEN 0 AND 3),
  explanation text NOT NULL,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','published','retired')),
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS fixit_civic_safety_questions_published_idx ON private.fixit_civic_safety_questions(topic,created_at) WHERE status='published';

CREATE TABLE IF NOT EXISTS private.fixit_civic_safety_attempts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  local_date date NOT NULL,
  attempt_no smallint NOT NULL CHECK (attempt_no IN (1,2)),
  question_ids uuid[] NOT NULL CHECK (cardinality(question_ids)=3),
  current_index smallint NOT NULL DEFAULT 0 CHECK (current_index BETWEEN 0 AND 3),
  score smallint NOT NULL DEFAULT 0 CHECK (score BETWEEN 0 AND 3),
  passed boolean,
  started_at timestamptz NOT NULL DEFAULT now(),
  completed_at timestamptz,
  UNIQUE(user_id,local_date,attempt_no)
);
CREATE TABLE IF NOT EXISTS private.fixit_civic_safety_responses (
  attempt_id uuid NOT NULL REFERENCES private.fixit_civic_safety_attempts(id) ON DELETE CASCADE,
  question_id uuid NOT NULL REFERENCES private.fixit_civic_safety_questions(id),
  question_index smallint NOT NULL CHECK (question_index BETWEEN 0 AND 2),
  selected_option smallint NOT NULL CHECK (selected_option BETWEEN 0 AND 3),
  is_correct boolean NOT NULL,
  answered_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(attempt_id,question_index),
  UNIQUE(attempt_id,question_id)
);

ALTER TABLE private.fixit_civic_safety_questions ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fixit_civic_safety_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fixit_civic_safety_responses ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.fixit_civic_safety_questions,private.fixit_civic_safety_attempts,private.fixit_civic_safety_responses FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION private.fixit_get_daily_civic_task_set(p_local_date date)
RETURNS text[] LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_tasks text[]; v_anchor date; v_cycle_start date; v_order text[]; v_day_index integer;
BEGIN
 SELECT task_keys INTO v_tasks FROM private.fixit_daily_civic_task_sets WHERE local_date=p_local_date;
 IF FOUND THEN RETURN v_tasks; END IF;
 SELECT effective_from INTO v_anchor FROM private.fixit_daily_task_rotation_config WHERE singleton=true;
 IF v_anchor IS NULL OR p_local_date < v_anchor THEN
   -- Existing pre-cutover days retain the original 18-task selection pool.
   SELECT ARRAY(
     SELECT k FROM unnest(ARRAY['referral_registration','support_or_challenge_report','share_report','share_poll','maintain_main_streak','maintain_power_streak','referred_user_locality_verification','visit_about_page','add_profile_image','enable_push_notifications','open_explore','enable_two_factor_auth','watch_video_guide','visit_complete_guide','get_locality_verified','update_gender','add_date_of_birth','vote_in_poll']::text[]) k
     ORDER BY gen_random_uuid() LIMIT 3
   ) INTO v_tasks;
 ELSE
   v_cycle_start := v_anchor + (((p_local_date-v_anchor)/10)*10);
   INSERT INTO private.fixit_daily_task_rotation_cycles(cycle_start,task_order)
   SELECT v_cycle_start,ARRAY(
     SELECT task_key FROM unnest(ARRAY['referral_registration','support_or_challenge_report','share_report','share_poll','maintain_main_streak','maintain_power_streak','referred_user_locality_verification','visit_about_page','add_profile_image','enable_push_notifications','open_explore','enable_two_factor_auth','watch_video_guide','visit_complete_guide','get_locality_verified','update_gender','add_date_of_birth','vote_in_poll','open_impact_tracker','view_state_leaderboard','read_verified_report','read_report_status_history','filter_explore_category','read_poll_scope','view_voted_poll_results','ask_fix_question','read_privacy_policy','read_evidence_upload_guide','review_points_activity','civic_safety_quiz']::text[]) task_key ORDER BY gen_random_uuid()
   ) ON CONFLICT(cycle_start) DO NOTHING;
   SELECT task_order INTO v_order FROM private.fixit_daily_task_rotation_cycles WHERE cycle_start=v_cycle_start;
   v_day_index := (p_local_date-v_cycle_start);
   v_tasks := ARRAY[v_order[v_day_index*3+1],v_order[v_day_index*3+2],v_order[v_day_index*3+3]];
 END IF;
 INSERT INTO private.fixit_daily_civic_task_sets(local_date,task_keys) VALUES(p_local_date,v_tasks)
 ON CONFLICT(local_date) DO NOTHING;
 SELECT task_keys INTO v_tasks FROM private.fixit_daily_civic_task_sets WHERE local_date=p_local_date;
 RETURN v_tasks;
END; $$;

CREATE OR REPLACE FUNCTION private.fixit_complete_daily_civic_task(
  p_user_id uuid,
  p_task_key text,
  p_source_id uuid DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_day date := private.fixit_wat_date();
  v_task_set text[];
  v_valid boolean := false;
  v_completed integer;
  v_points integer;
  v_ledger_id uuid;
  v_key text;
  v_evidence_ref text;
  v_evidence_details jsonb := '{}'::jsonb;
BEGIN
  IF p_user_id IS NULL OR p_task_key IS NULL THEN
    RETURN 0;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.fixit_feature_flags
    WHERE key = 'daily_civic_tasks_enabled' AND enabled
  ) THEN
    RETURN 0;
  END IF;

  v_task_set := private.fixit_get_daily_civic_task_set(v_day);
  IF NOT (p_task_key = ANY(v_task_set)) THEN
    RETURN 0;
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_user_id::text || ':' || v_day::text, 0)
  );

  IF EXISTS (
    SELECT 1
    FROM private.fixit_daily_civic_task_completions
    WHERE user_id = p_user_id
      AND local_date = v_day
      AND task_key = p_task_key
  ) THEN
    RETURN 0;
  END IF;

  CASE p_task_key
    WHEN 'referral_registration' THEN
      SELECT r.id::text,
             pg_catalog.jsonb_build_object(
               'referral_id', r.id
             )
        INTO v_evidence_ref, v_evidence_details
      FROM public.fixit_referrals r
      WHERE r.referrer_id = p_user_id
        AND r.referred_user_id IS NOT NULL
        AND (r.created_at AT TIME ZONE 'Africa/Lagos')::date = v_day
      ORDER BY r.created_at DESC
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'support_or_challenge_report' THEN
      SELECT v.need_id::text,
             pg_catalog.jsonb_build_object(
               'need_id', v.need_id,
               'vote', v.vote::text
             )
        INTO v_evidence_ref, v_evidence_details
      FROM public.need_votes v
      WHERE v.user_id = p_user_id
        AND (p_source_id IS NULL OR v.need_id = p_source_id)
        AND (v.created_at AT TIME ZONE 'Africa/Lagos')::date = v_day
        AND NOT EXISTS (
          SELECT 1 FROM public.community_points_ledger l
          WHERE l.user_id = v.user_id
            AND l.report_id = v.need_id
            AND (
              l.idempotency_key ILIKE '%switch%'
              OR l.idempotency_key ILIKE 'support-given-reversal:%'
              OR l.idempotency_key ILIKE 'challenge-reversal:%'
            )
        )
      ORDER BY v.created_at DESC
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'share_report' THEN
      SELECT e.activity_ref,
             pg_catalog.jsonb_build_object(
               'report_id', e.activity_ref,
               'share_action', e.details->>'share_action'
             )
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_reward_activity_events e
      WHERE e.user_id = p_user_id
        AND e.activity_type = 'share_report'
        AND e.local_date = v_day
        AND (p_source_id IS NULL OR e.activity_ref = p_source_id::text)
      ORDER BY e.occurred_at DESC
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'share_poll' THEN
      SELECT e.activity_ref,
             pg_catalog.jsonb_build_object(
               'poll_id', e.activity_ref,
               'share_action', e.details->>'share_action'
             )
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_reward_activity_events e
      WHERE e.user_id = p_user_id
        AND e.activity_type = 'share_poll'
        AND e.local_date = v_day
        AND (p_source_id IS NULL OR e.activity_ref = p_source_id::text)
      ORDER BY e.occurred_at DESC
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'maintain_main_streak' THEN
      SELECT 'main:' || s.last_activity_date::text,
             pg_catalog.jsonb_build_object(
               'streak_type', 'main',
               'current_streak', s.current_streak,
               'last_activity_date', s.last_activity_date
             )
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_user_streaks s
      WHERE s.user_id = p_user_id
        AND s.streak_type = 'main'
        AND s.last_activity_date = v_day
        AND s.current_streak >= 2
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'maintain_power_streak' THEN
      SELECT 'power:' || s.last_activity_date::text,
             pg_catalog.jsonb_build_object(
               'streak_type', 'power',
               'current_streak', s.current_streak,
               'last_activity_date', s.last_activity_date
             )
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_user_streaks s
      WHERE s.user_id = p_user_id
        AND s.streak_type = 'power'
        AND s.last_activity_date = v_day
        AND s.current_streak >= 2
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'referred_user_locality_verification' THEN
      SELECT e.details->>'referral_id',
             pg_catalog.jsonb_build_object('referral_id', e.details->>'referral_id')
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_reward_activity_events e
      WHERE e.user_id = p_user_id
        AND e.activity_type = 'referred_user_verified'
        AND e.local_date = v_day
      ORDER BY e.occurred_at DESC
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'visit_about_page' THEN
      SELECT p.proof_ref, p.details
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_daily_task_proofs p
      WHERE p.user_id = p_user_id AND p.local_date = v_day
        AND p.task_key = 'visit_about_page'
      ORDER BY p.completed_at DESC LIMIT 1;
      v_valid := FOUND;

    WHEN 'open_explore' THEN
      SELECT p.proof_ref, p.details
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_daily_task_proofs p
      WHERE p.user_id = p_user_id AND p.local_date = v_day
        AND p.task_key = 'open_explore'
      ORDER BY p.completed_at DESC LIMIT 1;
      v_valid := FOUND;

    WHEN 'visit_complete_guide' THEN
      SELECT p.proof_ref, p.details
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_daily_task_proofs p
      WHERE p.user_id = p_user_id AND p.local_date = v_day
        AND p.task_key = 'visit_complete_guide'
      ORDER BY p.completed_at DESC LIMIT 1;
      v_valid := FOUND;

    WHEN 'watch_video_guide' THEN
      SELECT p.proof_ref, p.details
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_daily_task_proofs p
      WHERE p.user_id = p_user_id AND p.local_date = v_day
        AND p.task_key = 'watch_video_guide'
      ORDER BY p.completed_at DESC LIMIT 1;
      v_valid := FOUND;

    WHEN 'add_profile_image' THEN
      SELECT p.avatar_url, pg_catalog.jsonb_build_object('profile_image_added', true)
        INTO v_evidence_ref, v_evidence_details
      FROM public.profiles p
      WHERE p.id = p_user_id
        AND NULLIF(pg_catalog.btrim(p.avatar_url), '') IS NOT NULL
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'enable_push_notifications' THEN
      SELECT ps.id::text, pg_catalog.jsonb_build_object('push_subscription_id', ps.id)
        INTO v_evidence_ref, v_evidence_details
      FROM public.push_subscriptions ps
      WHERE ps.user_id = p_user_id
      ORDER BY ps.updated_at DESC NULLS LAST, ps.created_at DESC
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'enable_two_factor_auth' THEN
      SELECT mf.id::text, pg_catalog.jsonb_build_object('factor_type', mf.factor_type, 'status', mf.status)
        INTO v_evidence_ref, v_evidence_details
      FROM auth.mfa_factors mf
      WHERE mf.user_id = p_user_id
        AND mf.status = 'verified'
        AND mf.factor_type = 'totp'
      ORDER BY mf.created_at DESC
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'get_locality_verified' THEN
      SELECT p.id::text, pg_catalog.jsonb_build_object(
        'locality_verified', p.locality_verified,
        'locality_verification_level', p.locality_verification_level::text
      )
        INTO v_evidence_ref, v_evidence_details
      FROM public.profiles p
      WHERE p.id = p_user_id
        AND p.locality_verified IS TRUE
        AND p.locality_verification_level IN ('lga', 'community')
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'update_gender' THEN
      SELECT d.user_id::text, pg_catalog.jsonb_build_object('gender_provided', true)
        INTO v_evidence_ref, v_evidence_details
      FROM public.profile_demographics d
      WHERE d.user_id = p_user_id AND d.gender IS NOT NULL
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'add_date_of_birth' THEN
      SELECT b.user_id::text, pg_catalog.jsonb_build_object('date_of_birth_provided', true)
        INTO v_evidence_ref, v_evidence_details
      FROM private.fixit_user_birth_dates b
      WHERE b.user_id = p_user_id AND b.date_of_birth IS NOT NULL
      LIMIT 1;
      v_valid := FOUND;

    WHEN 'vote_in_poll' THEN
      SELECT b.poll_id::text, pg_catalog.jsonb_build_object('poll_id', b.poll_id)
        INTO v_evidence_ref, v_evidence_details
      FROM public.voting_ballots b
      WHERE b.user_id = p_user_id
        AND (b.created_at AT TIME ZONE 'Africa/Lagos')::date = v_day
      ORDER BY b.created_at DESC
      LIMIT 1;
      v_valid := FOUND;


    WHEN 'open_impact_tracker' THEN
      SELECT p.proof_ref, p.details INTO v_evidence_ref, v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL ORDER BY p.completed_at DESC LIMIT 1;
      v_valid := FOUND;
    WHEN 'view_state_leaderboard' THEN
      SELECT p.proof_ref, p.details INTO v_evidence_ref, v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL AND p.proof_ref <> '' ORDER BY p.completed_at DESC LIMIT 1;
      v_valid := FOUND;
    WHEN 'read_verified_report' THEN
      SELECT p.proof_ref,p.details INTO v_evidence_ref,v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL AND ((EXISTS(SELECT 1 FROM public.needs n WHERE n.id::text=p.proof_ref AND n.status::text IN ('verified','verified_qualified'))) OR (p.proof_ref='fallback:verified-report-guide' AND NOT EXISTS(SELECT 1 FROM public.needs n WHERE n.status::text IN ('verified','verified_qualified')))) LIMIT 1;
      v_valid := FOUND;
    WHEN 'read_report_status_history' THEN
      SELECT p.proof_ref,p.details INTO v_evidence_ref,v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL AND (EXISTS(SELECT 1 FROM public.needs n WHERE n.id::text=p.proof_ref) OR (p.proof_ref='fallback:report-status-guide' AND NOT EXISTS(SELECT 1 FROM public.needs))) LIMIT 1;
      v_valid := FOUND;
    WHEN 'filter_explore_category' THEN
      SELECT p.proof_ref,p.details INTO v_evidence_ref,v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL AND p.proof_ref <> '' LIMIT 1;
      v_valid := FOUND;
    WHEN 'read_poll_scope' THEN
      SELECT p.proof_ref,p.details INTO v_evidence_ref,v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL AND ((EXISTS(SELECT 1 FROM public.voting_polls q WHERE q.id::text=p.proof_ref AND q.status='published')) OR (p.proof_ref='fallback:poll-scope-guide' AND NOT EXISTS(SELECT 1 FROM public.voting_polls q WHERE q.status='published'))) LIMIT 1;
      v_valid := FOUND;
    WHEN 'view_voted_poll_results' THEN
      SELECT p.proof_ref,p.details INTO v_evidence_ref,v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL AND (EXISTS(SELECT 1 FROM public.voting_ballots b WHERE b.user_id=p_user_id AND b.poll_id::text=p.proof_ref) OR (p.proof_ref='fallback:poll-results-guide' AND NOT EXISTS(SELECT 1 FROM public.voting_ballots b WHERE b.user_id=p_user_id))) LIMIT 1;
      v_valid := FOUND;
    WHEN 'ask_fix_question' THEN
      SELECT p.proof_ref,p.details INTO v_evidence_ref,v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL AND length(coalesce(p.details->>'question','')) >= 5 LIMIT 1;
      v_valid := FOUND;
    WHEN 'read_privacy_policy' THEN
      SELECT p.proof_ref,p.details INTO v_evidence_ref,v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL LIMIT 1;
      v_valid := FOUND;
    WHEN 'read_evidence_upload_guide' THEN
      SELECT p.proof_ref,p.details INTO v_evidence_ref,v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL LIMIT 1;
      v_valid := FOUND;
    WHEN 'review_points_activity' THEN
      SELECT p.proof_ref,p.details INTO v_evidence_ref,v_evidence_details FROM private.fixit_daily_task_proofs p WHERE p.user_id=p_user_id AND p.local_date=v_day AND p.task_key=p_task_key AND p.verified_at IS NOT NULL LIMIT 1;
      v_valid := FOUND;
    WHEN 'civic_safety_quiz' THEN
      SELECT a.id::text, pg_catalog.jsonb_build_object('attempt_id',a.id,'score',a.score) INTO v_evidence_ref,v_evidence_details FROM private.fixit_civic_safety_attempts a WHERE a.user_id=p_user_id AND a.local_date=v_day AND a.passed IS TRUE ORDER BY a.attempt_no LIMIT 1;
      v_valid := FOUND;
    ELSE
      v_valid := false;
  END CASE;

  IF NOT v_valid THEN
    RETURN 0;
  END IF;

  SELECT count(*)::integer
    INTO v_completed
    FROM private.fixit_daily_civic_task_completions
   WHERE user_id = p_user_id AND local_date = v_day;

  IF v_completed >= 3 THEN
    RETURN 0;
  END IF;

  v_points := CASE v_completed WHEN 0 THEN 1 WHEN 1 THEN 2 ELSE 3 END;
  v_key := 'daily-civic-task:' || p_user_id::text || ':' || v_day::text || ':' || p_task_key;

  INSERT INTO public.community_points_ledger
    (user_id, points, event_type, idempotency_key, details)
  VALUES
    (p_user_id, v_points, 'daily_civic_task', v_key,
     pg_catalog.jsonb_build_object(
       'qualification', 'automatic',
       'reason', 'daily_civic_task_completed',
       'task_key', p_task_key,
       'local_date', v_day,
       'completion_number', v_completed + 1,
       'timezone', 'Africa/Lagos',
       'evidence_ref', v_evidence_ref,
       'evidence', v_evidence_details
     ))
  ON CONFLICT (idempotency_key) DO NOTHING
  RETURNING id INTO v_ledger_id;

  IF v_ledger_id IS NULL THEN
    RETURN 0;
  END IF;

  INSERT INTO private.fixit_daily_civic_task_completions
    (user_id, local_date, task_key, points_awarded, source_ref)
  VALUES
    (p_user_id, v_day, p_task_key, v_points, v_evidence_ref)
  ON CONFLICT (user_id, local_date, task_key) DO NOTHING;

  RETURN v_points;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_daily_civic_task_proof(p_task_key text,p_proof_ref text DEFAULT '',p_details jsonb DEFAULT '{}'::jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_user uuid:=auth.uid(); v_day date:=private.fixit_wat_date(); v_points integer; v_ref text:=coalesce(p_proof_ref,''); v_started timestamptz;
BEGIN
 IF v_user IS NULL THEN RAISE EXCEPTION 'Sign in to complete this task.'; END IF;
 IF p_task_key IS NULL OR p_task_key NOT IN ('open_impact_tracker','view_state_leaderboard','read_verified_report','read_report_status_history','filter_explore_category','read_poll_scope','view_voted_poll_results','ask_fix_question','read_privacy_policy','read_evidence_upload_guide','review_points_activity') THEN RAISE EXCEPTION 'Unsupported task proof.'; END IF;
 IF length(v_ref)>256 OR octet_length(coalesce(p_details::text,''))>2000 THEN RAISE EXCEPTION 'Task proof is too large.'; END IF;
 IF NOT (p_task_key=ANY(private.fixit_get_daily_civic_task_set(v_day))) THEN RAISE EXCEPTION 'This task is not assigned today.'; END IF;
 IF p_task_key='read_verified_report' AND NOT EXISTS(SELECT 1 FROM public.needs n WHERE n.id::text=v_ref AND n.status::text IN ('verified','verified_qualified')) THEN IF v_ref='fallback:verified-report-guide' AND NOT EXISTS(SELECT 1 FROM public.needs n WHERE n.status::text IN ('verified','verified_qualified')) THEN NULL; ELSE RAISE EXCEPTION 'Choose a verified report to review.'; END IF; END IF;
 IF p_task_key='read_report_status_history' AND NOT EXISTS(SELECT 1 FROM public.needs n WHERE n.id::text=v_ref) THEN IF v_ref='fallback:report-status-guide' AND NOT EXISTS(SELECT 1 FROM public.needs) THEN NULL; ELSE RAISE EXCEPTION 'Choose an existing report.'; END IF; END IF;
 IF p_task_key='read_poll_scope' AND NOT EXISTS(SELECT 1 FROM public.voting_polls q WHERE q.id::text=v_ref AND q.status='published') THEN IF v_ref='fallback:poll-scope-guide' AND NOT EXISTS(SELECT 1 FROM public.voting_polls q WHERE q.status='published') THEN NULL; ELSE RAISE EXCEPTION 'Choose a published poll.'; END IF; END IF;
 IF p_task_key='view_voted_poll_results' THEN SELECT b.poll_id::text INTO v_ref FROM public.voting_ballots b WHERE b.user_id=v_user AND (v_ref='' OR b.poll_id::text=v_ref) ORDER BY b.created_at DESC LIMIT 1; IF v_ref IS NULL OR v_ref='' THEN IF NOT EXISTS(SELECT 1 FROM public.voting_ballots b WHERE b.user_id=v_user) THEN v_ref:='fallback:poll-results-guide'; ELSE RAISE EXCEPTION 'You must have voted in an eligible poll.'; END IF; END IF; END IF;
 IF p_task_key='filter_explore_category' AND v_ref NOT IN ('Water & Sanitation','Education','Healthcare','Roads & Transportation','Electricity & Energy','Agriculture','Environment & Waste','Community Infrastructure','Skills & Employment','Economic Empowerment','Social Welfare','Public Safety Infrastructure','Sports & Recreation','Other') THEN RAISE EXCEPTION 'Choose a valid Explore category.'; END IF;
 IF p_task_key='view_state_leaderboard' AND NOT EXISTS(SELECT 1 FROM public.profiles pr WHERE pr.id=v_user AND pr.locality_verified IS TRUE AND nullif(trim(pr.state),'') IS NOT NULL) THEN v_ref:='fallback:national-leaderboard'; END IF;
 IF p_task_key='ask_fix_question' AND length(coalesce(p_details->>'question','')) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'Ask a FixIt question between 5 and 500 characters.'; END IF;
 INSERT INTO private.fixit_daily_task_proofs(user_id,local_date,task_key,proof_ref,details)
 VALUES(v_user,v_day,p_task_key,v_ref,coalesce(p_details,'{}'::jsonb))
 ON CONFLICT(user_id,local_date,task_key,proof_ref) DO NOTHING;
 SELECT started_at INTO v_started FROM private.fixit_daily_task_proofs WHERE user_id=v_user AND local_date=v_day AND task_key=p_task_key AND proof_ref=v_ref;
 IF v_started IS NULL OR now()-v_started < interval '8 seconds' THEN RETURN 0; END IF;
 UPDATE private.fixit_daily_task_proofs SET verified_at=coalesce(verified_at,now()) WHERE user_id=v_user AND local_date=v_day AND task_key=p_task_key AND proof_ref=v_ref;
 v_points:=private.fixit_complete_daily_civic_task(v_user,p_task_key,NULL);
 RETURN v_points;
END; $$;
REVOKE ALL ON FUNCTION public.record_daily_civic_task_proof(text,text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.record_daily_civic_task_proof(text,text,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.start_civic_safety_quiz()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_user uuid:=auth.uid(); v_day date:=private.fixit_wat_date(); v_attempt private.fixit_civic_safety_attempts%ROWTYPE; v_no integer; v_ids uuid[]; v_q private.fixit_civic_safety_questions%ROWTYPE;
BEGIN
 IF v_user IS NULL THEN RAISE EXCEPTION 'Sign in to take the quiz.'; END IF;
 IF NOT ('civic_safety_quiz'=ANY(private.fixit_get_daily_civic_task_set(v_day))) THEN RAISE EXCEPTION 'The Civic Safety Quiz is not assigned today.'; END IF;
 IF EXISTS(SELECT 1 FROM private.fixit_civic_safety_attempts WHERE user_id=v_user AND local_date=v_day AND passed IS TRUE) THEN RAISE EXCEPTION 'You have already passed today’s Civic Safety Quiz.'; END IF;
 SELECT * INTO v_attempt FROM private.fixit_civic_safety_attempts WHERE user_id=v_user AND local_date=v_day AND completed_at IS NULL ORDER BY attempt_no DESC LIMIT 1;
 IF FOUND THEN
   SELECT * INTO v_q FROM private.fixit_civic_safety_questions WHERE id=v_attempt.question_ids[v_attempt.current_index+1];
   RETURN jsonb_build_object('attempt_id',v_attempt.id,'attempt_no',v_attempt.attempt_no,'index',v_attempt.current_index,'question',jsonb_build_object('id',v_q.id,'topic',v_q.topic,'question',v_q.question,'options',v_q.options));
 END IF;
 SELECT coalesce(max(attempt_no),0)+1 INTO v_no FROM private.fixit_civic_safety_attempts WHERE user_id=v_user AND local_date=v_day;
 IF v_no>2 THEN RAISE EXCEPTION 'You have used both quiz attempts for today.'; END IF;
 SELECT array_agg(id) INTO v_ids FROM (SELECT q.id FROM private.fixit_civic_safety_questions q WHERE q.status='published' AND NOT EXISTS (SELECT 1 FROM private.fixit_civic_safety_attempts old CROSS JOIN unnest(old.question_ids) used_id WHERE old.user_id=v_user AND old.local_date=v_day AND used_id=q.id) ORDER BY gen_random_uuid() LIMIT 3) q;
 IF coalesce(cardinality(v_ids),0)<>3 THEN RAISE EXCEPTION 'The Civic Safety Quiz is not available yet.'; END IF;
 INSERT INTO private.fixit_civic_safety_attempts(user_id,local_date,attempt_no,question_ids) VALUES(v_user,v_day,v_no,v_ids) RETURNING * INTO v_attempt;
 SELECT * INTO v_q FROM private.fixit_civic_safety_questions WHERE id=v_ids[1];
 RETURN jsonb_build_object('attempt_id',v_attempt.id,'attempt_no',v_no,'index',0,'question',jsonb_build_object('id',v_q.id,'topic',v_q.topic,'question',v_q.question,'options',v_q.options));
END; $$;
REVOKE ALL ON FUNCTION public.start_civic_safety_quiz() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.start_civic_safety_quiz() TO authenticated;

CREATE OR REPLACE FUNCTION public.answer_civic_safety_quiz(p_attempt_id uuid,p_question_id uuid,p_selected_option smallint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_user uuid:=auth.uid(); v_a private.fixit_civic_safety_attempts%ROWTYPE; v_q private.fixit_civic_safety_questions%ROWTYPE; v_correct boolean; v_next private.fixit_civic_safety_questions%ROWTYPE; v_pass boolean; v_awarded integer:=0;
BEGIN
 IF v_user IS NULL OR p_selected_option NOT BETWEEN 0 AND 3 OR p_question_id IS NULL THEN RAISE EXCEPTION 'Invalid quiz response.'; END IF;
 SELECT * INTO v_a FROM private.fixit_civic_safety_attempts WHERE id=p_attempt_id AND user_id=v_user FOR UPDATE;
 IF NOT FOUND OR v_a.completed_at IS NOT NULL OR v_a.current_index>=3 THEN RAISE EXCEPTION 'This quiz attempt is no longer active.'; END IF;
 IF v_a.question_ids[v_a.current_index+1] <> p_question_id OR EXISTS(SELECT 1 FROM private.fixit_civic_safety_responses r WHERE r.attempt_id=v_a.id AND r.question_id=p_question_id) THEN RAISE EXCEPTION 'This question was already answered or is not the current question.'; END IF;
 SELECT * INTO v_q FROM private.fixit_civic_safety_questions WHERE id=p_question_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Question is no longer available.'; END IF;
 v_correct:=p_selected_option=v_q.correct_option;
 INSERT INTO private.fixit_civic_safety_responses(attempt_id,question_id,question_index,selected_option,is_correct) VALUES(v_a.id,v_q.id,v_a.current_index,p_selected_option,v_correct);
 UPDATE private.fixit_civic_safety_attempts SET current_index=current_index+1,score=score+CASE WHEN v_correct THEN 1 ELSE 0 END WHERE id=v_a.id RETURNING * INTO v_a;
 IF v_a.current_index<3 THEN
   SELECT * INTO v_next FROM private.fixit_civic_safety_questions WHERE id=v_a.question_ids[v_a.current_index+1];
   RETURN jsonb_build_object('correct',v_correct,'explanation',v_q.explanation,'complete',false,'next_question',jsonb_build_object('id',v_next.id,'topic',v_next.topic,'question',v_next.question,'options',v_next.options));
 END IF;
 v_pass:=v_a.score>=2;
 UPDATE private.fixit_civic_safety_attempts SET passed=v_pass,completed_at=now() WHERE id=v_a.id;
 IF v_pass THEN v_awarded:=private.fixit_complete_daily_civic_task(v_user,'civic_safety_quiz',NULL); END IF;
 RETURN jsonb_build_object('correct',v_correct,'explanation',v_q.explanation,'complete',true,'score',v_a.score,'passed',v_pass,'points_awarded',v_awarded,'retry_available',NOT v_pass AND v_a.attempt_no=1 AND (SELECT count(*) FROM private.fixit_civic_safety_questions WHERE status='published')>=6);
END; $$;
REVOKE ALL ON FUNCTION public.answer_civic_safety_quiz(uuid,uuid,smallint) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.answer_civic_safety_quiz(uuid,uuid,smallint) TO authenticated;

-- Admin question management is RPC-only and requires AAL2.
CREATE OR REPLACE FUNCTION public.admin_save_civic_safety_question(p_id uuid,p_topic text,p_question text,p_options jsonb,p_correct smallint,p_explanation text,p_status text DEFAULT 'draft')
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$ DECLARE v_id uuid; BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() OR coalesce(auth.jwt()->>'aal','aal1')<>'aal2' THEN RAISE EXCEPTION 'Admin authenticator verification is required.'; END IF;
 IF p_topic NOT IN ('safe_evidence','support_challenge','verification','account_security','mock_polls') OR jsonb_typeof(p_options)<>'array' OR jsonb_array_length(p_options)<>4 OR p_correct NOT BETWEEN 0 AND 3 OR p_status NOT IN ('draft','published','retired') THEN RAISE EXCEPTION 'Invalid question data.'; END IF;
 IF p_id IS NULL THEN INSERT INTO private.fixit_civic_safety_questions(topic,question,options,correct_option,explanation,status) VALUES(p_topic,p_question,p_options,p_correct,p_explanation,p_status) RETURNING id INTO v_id;
 ELSE
   IF NOT EXISTS(SELECT 1 FROM private.fixit_civic_safety_questions WHERE id=p_id) THEN RAISE EXCEPTION 'Question not found.'; END IF;
   IF EXISTS(SELECT 1 FROM private.fixit_civic_safety_questions WHERE id=p_id AND status='published') THEN
     IF p_status='retired' THEN
       UPDATE private.fixit_civic_safety_questions SET status='retired',updated_at=now() WHERE id=p_id RETURNING id INTO v_id;
     ELSE
       INSERT INTO private.fixit_civic_safety_questions(topic,question,options,correct_option,explanation,status,version)
       SELECT p_topic,p_question,p_options,p_correct,p_explanation,'draft',version+1 FROM private.fixit_civic_safety_questions WHERE id=p_id RETURNING id INTO v_id;
     END IF;
   ELSE
     UPDATE private.fixit_civic_safety_questions SET topic=p_topic,question=p_question,options=p_options,correct_option=p_correct,explanation=p_explanation,status=p_status,version=version+1,updated_at=now() WHERE id=p_id RETURNING id INTO v_id;
   END IF;
 END IF;
 RETURN v_id;
END; $$;
REVOKE ALL ON FUNCTION public.admin_save_civic_safety_question(uuid,text,text,jsonb,smallint,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_save_civic_safety_question(uuid,text,text,jsonb,smallint,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_civic_safety_quiz_analytics()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$ DECLARE v jsonb; BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() OR coalesce(auth.jwt()->>'aal','aal1')<>'aal2' THEN RAISE EXCEPTION 'Admin authenticator verification is required.'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('question_id',q.id,'question',q.question,'topic',q.topic,'attempts',coalesce(x.total,0),'missed',coalesce(x.missed,0)) ORDER BY coalesce(x.missed,0) DESC),'[]'::jsonb) INTO v FROM private.fixit_civic_safety_questions q LEFT JOIN (SELECT question_id,count(*) total,count(*) FILTER(WHERE NOT is_correct) missed FROM private.fixit_civic_safety_responses GROUP BY question_id) x ON x.question_id=q.id;
 RETURN v;
END; $$;
REVOKE ALL ON FUNCTION public.admin_civic_safety_quiz_analytics() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_civic_safety_quiz_analytics() TO authenticated;


CREATE OR REPLACE FUNCTION public.admin_list_civic_safety_questions()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$ DECLARE v jsonb; BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() OR coalesce(auth.jwt()->>'aal','aal1')<>'aal2' THEN RAISE EXCEPTION 'Admin authenticator verification is required.'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'topic',topic,'question',question,'options',options,'correct_option',correct_option,'explanation',explanation,'status',status,'version',version) ORDER BY created_at DESC),'[]'::jsonb) INTO v FROM private.fixit_civic_safety_questions;
 RETURN v;
END; $$;
REVOKE ALL ON FUNCTION public.admin_list_civic_safety_questions() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_list_civic_safety_questions() TO authenticated;

CREATE OR REPLACE FUNCTION public.get_my_reward_progress()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_day date := private.fixit_wat_date();
  v_tasks_enabled boolean;
  v_main_enabled boolean;
  v_power_enabled boolean;
  v_task_keys text[];
  v_tasks jsonb := '[]'::jsonb;
  v_task_key text;
  v_completed_count integer := 0;
  v_points_earned integer := 0;
  v_main_current integer := 0;
  v_main_longest integer := 0;
  v_main_last date;
  v_power_current integer := 0;
  v_power_longest integer := 0;
  v_power_last date;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Sign in to view your reward progress.';
  END IF;

  SELECT COALESCE(bool_or(enabled), false) INTO v_tasks_enabled
  FROM public.fixit_feature_flags
  WHERE key = 'daily_civic_tasks_enabled';

  SELECT COALESCE(bool_or(enabled), false) INTO v_main_enabled
  FROM public.fixit_feature_flags
  WHERE key = 'main_streak_rewards_enabled';

  SELECT COALESCE(bool_or(enabled), false) INTO v_power_enabled
  FROM public.fixit_feature_flags
  WHERE key = 'power_streak_rewards_enabled';

  IF v_tasks_enabled THEN
    v_task_keys := private.fixit_get_daily_civic_task_set(v_day);

    FOREACH v_task_key IN ARRAY v_task_keys LOOP
      PERFORM private.fixit_complete_daily_civic_task(v_user, v_task_key, NULL);
    END LOOP;

    SELECT COALESCE(
      pg_catalog.jsonb_agg(
        pg_catalog.jsonb_build_object(
          'key', task.task_key,
          'title', CASE task.task_key
            WHEN 'referral_registration' THEN 'Refer a friend who registers'
            WHEN 'support_or_challenge_report' THEN 'Support or challenge a report'
            WHEN 'share_report' THEN 'Share a community report'
            WHEN 'share_poll' THEN 'Share a civic poll'
            WHEN 'maintain_main_streak' THEN 'Maintain your Main Streak'
            WHEN 'maintain_power_streak' THEN 'Maintain your Power Streak'
            WHEN 'referred_user_locality_verification' THEN 'Get a referred user locality-verified'
            WHEN 'visit_about_page' THEN 'Visit the About page'
            WHEN 'add_profile_image' THEN 'Add a profile image'
            WHEN 'enable_push_notifications' THEN 'Enable Push notifications'
            WHEN 'open_explore' THEN 'Open Explore'
            WHEN 'enable_two_factor_auth' THEN 'Enable 2FA Authentication'
            WHEN 'watch_video_guide' THEN 'Watch a video guide'
            WHEN 'visit_complete_guide' THEN 'Visit Complete Guide page'
            WHEN 'get_locality_verified' THEN 'Get Locality verified'
            WHEN 'update_gender' THEN 'Update your gender'
            WHEN 'add_date_of_birth' THEN 'Add date of birth'
            WHEN 'vote_in_poll' THEN 'Vote in a poll'
            WHEN 'open_impact_tracker' THEN 'Open the Impact tracker'
            WHEN 'view_state_leaderboard' THEN 'View your state leaderboard'
            WHEN 'read_verified_report' THEN 'Read a verified report'
            WHEN 'read_report_status_history' THEN 'Check a report status history'
            WHEN 'filter_explore_category' THEN 'Filter Explore by category'
            WHEN 'read_poll_scope' THEN 'Read a poll scope and closing date'
            WHEN 'view_voted_poll_results' THEN 'View results for a poll you voted in'
            WHEN 'ask_fix_question' THEN 'Ask Fix a question about FixIt'
            WHEN 'read_privacy_policy' THEN 'Read the Privacy policy'
            WHEN 'read_evidence_upload_guide' THEN 'Read the evidence-upload safety chapter'
            WHEN 'review_points_activity' THEN 'Review recent points activity'
            WHEN 'civic_safety_quiz' THEN 'Complete the Civic Safety Quiz'
            ELSE 'Daily Civic Task'
          END,
          'description', CASE task.task_key
            WHEN 'referral_registration' THEN 'A friend you invited registers with your referral code.'
            WHEN 'support_or_challenge_report' THEN 'Cast your one-time support or challenge vote on a report.'
            WHEN 'share_report' THEN 'Complete a report share using FixIt’s share or copy-link action.'
            WHEN 'share_poll' THEN 'Complete a poll share using FixIt’s share or copy-link action.'
            WHEN 'maintain_main_streak' THEN 'Continue your Main Streak by claiming today’s five daily points after yesterday’s claim.'
            WHEN 'maintain_power_streak' THEN 'Continue your Power Streak with a qualifying civic action today and yesterday.'
            WHEN 'referred_user_locality_verification' THEN 'A person you referred completes locality verification today.'
            WHEN 'visit_about_page' THEN 'Visit the About page during this WAT calendar day.'
            WHEN 'add_profile_image' THEN 'Add a profile image to your FixIt account. Existing profile images count automatically.'
            WHEN 'enable_push_notifications' THEN 'Enable FixIt push notifications on a device. An existing push subscription counts automatically.'
            WHEN 'open_explore' THEN 'Open the Explore section during this WAT calendar day.'
            WHEN 'enable_two_factor_auth' THEN 'Enable authenticator two-factor authentication. A verified authenticator counts automatically.'
            WHEN 'watch_video_guide' THEN 'Watch at least 80% of one published video guide.'
            WHEN 'visit_complete_guide' THEN 'Visit the Complete Guide page during this WAT calendar day.'
            WHEN 'get_locality_verified' THEN 'Complete your own locality verification. Existing valid verification counts automatically.'
            WHEN 'update_gender' THEN 'Save your gender in personal information. An existing saved value counts automatically.'
            WHEN 'add_date_of_birth' THEN 'Add your date of birth to your private account information. An existing date counts automatically.'
            WHEN 'vote_in_poll' THEN 'Cast a valid ballot in an open civic poll today.'
            WHEN 'open_impact_tracker' THEN 'Open the community Impact tracker and review its published information.'
            WHEN 'view_state_leaderboard' THEN 'Open the leaderboard for your verified state.'
            WHEN 'read_verified_report' THEN 'Open and review the details of a verified community report.'
            WHEN 'read_report_status_history' THEN 'Review the status history of an existing community report.'
            WHEN 'filter_explore_category' THEN 'Choose a category filter in Explore and review the filtered results.'
            WHEN 'read_poll_scope' THEN 'Read the scope and closing date of a published civic poll.'
            WHEN 'view_voted_poll_results' THEN 'Review aggregated results for a poll in which you have cast a ballot.'
            WHEN 'ask_fix_question' THEN 'Ask Fix a question about how FixIt works.'
            WHEN 'read_privacy_policy' THEN 'Open and review the FixIt Privacy Policy.'
            WHEN 'read_evidence_upload_guide' THEN 'Read the Complete Guide chapter about safe evidence uploads.'
            WHEN 'review_points_activity' THEN 'Open your recent points activity and review the entries.'
            WHEN 'civic_safety_quiz' THEN 'Answer three Civic Safety questions; pass with at least two correct answers.'
            ELSE ''
          END,
          'completed', completion.task_key IS NOT NULL,
          'points_awarded', COALESCE(completion.points_awarded, 0)
        )
        ORDER BY task.ordinality
      ),
      '[]'::jsonb
    )
    INTO v_tasks
    FROM pg_catalog.unnest(v_task_keys) WITH ORDINALITY AS task(task_key, ordinality)
    LEFT JOIN private.fixit_daily_civic_task_completions completion
      ON completion.user_id = v_user
     AND completion.local_date = v_day
     AND completion.task_key = task.task_key;

    SELECT count(*)::integer, COALESCE(sum(points_awarded), 0)::integer
      INTO v_completed_count, v_points_earned
      FROM private.fixit_daily_civic_task_completions
     WHERE user_id = v_user AND local_date = v_day;
  END IF;

  SELECT current_streak, longest_streak, last_activity_date
    INTO v_main_current, v_main_longest, v_main_last
    FROM private.fixit_user_streaks
   WHERE user_id = v_user AND streak_type = 'main';

  SELECT current_streak, longest_streak, last_activity_date
    INTO v_power_current, v_power_longest, v_power_last
    FROM private.fixit_user_streaks
   WHERE user_id = v_user AND streak_type = 'power';

  IF v_main_last IS NULL OR v_main_last < v_day - 1 THEN
    v_main_current := 0;
  END IF;

  IF v_power_last IS NULL OR v_power_last < v_day - 1 THEN
    v_power_current := 0;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'local_date', v_day,
    'timezone', 'Africa/Lagos',
    'main_streak_enabled', v_main_enabled,
    'power_streak_enabled', v_power_enabled,
    'daily_tasks_enabled', v_tasks_enabled,
    'main_streak', pg_catalog.jsonb_build_object(
      'current_streak', COALESCE(v_main_current, 0),
      'longest_streak', COALESCE(v_main_longest, 0),
      'last_activity_date', v_main_last
    ),
    'power_streak', pg_catalog.jsonb_build_object(
      'current_streak', COALESCE(v_power_current, 0),
      'longest_streak', COALESCE(v_power_longest, 0),
      'last_activity_date', v_power_last
    ),
    'daily_tasks', pg_catalog.jsonb_build_object(
      'tasks', v_tasks,
      'completed_count', v_completed_count,
      'points_earned', v_points_earned,
      'maximum_points', 6
    )
  );
END;
$$;
NOTIFY pgrst,'reload schema';

-- Seed all 60 user-approved Civic Safety Quiz questions as published.
INSERT INTO private.fixit_civic_safety_questions(topic,question,options,correct_option,explanation,status)
VALUES
  ('safe_evidence','What should you upload as report evidence?','["A clear, authentic photo related to the reported issue","A screenshot of someone’s private messages","A photo of an unrelated event","A document containing another person’s identity number"]'::jsonb,0,'Use authentic evidence that directly relates to the community need.','published'),
  ('safe_evidence','What is the safest approach when a photograph shows identifiable people?','["Upload it without checking","Obtain an appropriate basis and consent, or avoid uploading it","Add their phone numbers to the caption","Tag them publicly"]'::jsonb,1,'Avoid identifiable images of people unless you have an appropriate basis and consent.','published'),
  ('safe_evidence','Which item should not be uploaded as public report evidence?','["A photograph of a damaged public road","A photograph of a broken borehole","A private identity document","A photograph of a public facility"]'::jsonb,2,'Do not upload private identity documents or sensitive personal information.','published'),
  ('safe_evidence','What should you do before submitting evidence?','["Check that it is relevant and contains no private information","Add personal phone numbers","Include every file on your phone","Use an unrelated image"]'::jsonb,0,'Review each file for relevance and personal information before submitting.','published'),
  ('safe_evidence','What does the upload limit shown in the report form mean?','["It can be ignored","Each selected file must meet the displayed size and type limits","Only PDFs are accepted","The limit applies to the report title"]'::jsonb,1,'The report form displays the permitted evidence types and file-size limits.','published'),
  ('safe_evidence','Which is an appropriate report photograph?','["A clear image of the reported damaged public facility","A stranger’s medical record","A private bank statement","An unrelated selfie"]'::jsonb,0,'Evidence should document the reported issue, not expose unrelated private records.','published'),
  ('safe_evidence','Should you add private contact details to a public report?','["Yes, always","Only if the report is urgent","No, avoid personal contact details","Only in the title"]'::jsonb,2,'FixIt warns users not to include private addresses or personal contact details.','published'),
  ('safe_evidence','What should you do if a photo contains sensitive information in the background?','["Upload it anyway","Choose another photo or remove the sensitive information before upload","Post the information in the description","Share it publicly first"]'::jsonb,1,'Do not expose sensitive information through evidence images.','published'),
  ('safe_evidence','Why should evidence be authentic?','["It helps reviewers assess the actual issue","It makes the report look popular","It guarantees verification","It awards extra points"]'::jsonb,0,'Authentic evidence helps people assess the reported community need.','published'),
  ('safe_evidence','Can an image alone guarantee that a report will be verified?','["Yes","No, reports are subject to the platform review process","Only if it is high resolution","Only if shared widely"]'::jsonb,1,'Evidence supports a report but does not replace independent review.','published'),
  ('safe_evidence','What is a safe choice when you lack permission to publish someone’s identifiable image?','["Upload it anyway","Avoid uploading it or use non-identifying evidence","Add their name","Ask others to repost it"]'::jsonb,1,'Do not publish identifiable images without an appropriate basis and consent.','published'),
  ('safe_evidence','Which files does the report form currently describe as supported?','["JPG, PNG and WEBP images","Any executable file","Audio only","Password-protected archives"]'::jsonb,0,'The report form specifies JPG, PNG and WEBP images.','published'),
  ('support_challenge','When should you support a report?','["When it describes a genuine need deserving attention","Whenever the reporter is your friend","To earn points without reading","To oppose every challenge"]'::jsonb,0,'Support a genuine community need after reviewing the report.','published'),
  ('support_challenge','When is a challenge appropriate?','["When you disagree with the reporter personally","When information appears inaccurate, duplicated, misleading or resolved","Whenever a report is popular","To punish a user"]'::jsonb,1,'Challenge should identify a specific evidence-based concern.','published'),
  ('support_challenge','What should a challenge reason contain?','["Threats","A specific explanation of the concern","An unrelated political opinion","A phone number"]'::jsonb,1,'Challenges should be specific and evidence-minded, not abusive.','published'),
  ('support_challenge','Can you change your report vote after submitting it?','["Yes, repeatedly","No, the vote is final","Only after sharing","Only by creating another account"]'::jsonb,1,'Each account may support or challenge a report only once.','published'),
  ('support_challenge','Does community support automatically verify a report?','["Yes","No, support does not replace independent verification","Only after ten votes","Only for urgent reports"]'::jsonb,1,'Community votes indicate local support but do not replace independent verification.','published'),
  ('support_challenge','What should you do before supporting or challenging?','["Read the report","Share it without opening","Guess from the title","Ask another user to vote for you"]'::jsonb,0,'Read the report and its evidence before taking action.','published'),
  ('support_challenge','What is an inappropriate reason to challenge?','["A documented duplicate","A specific factual error","Personal retaliation against the reporter","A resolved issue"]'::jsonb,2,'Do not use challenges to harass, threaten or retaliate.','published'),
  ('support_challenge','Are individual report authors publicly named?','["Always","No, identity is limited to reduce harassment","Only to challengers","Only on leaderboards"]'::jsonb,1,'Report authors are not publicly named to reduce harassment.','published'),
  ('support_challenge','Can you support your own report?','["Yes, to increase its score","No, the system prevents self-voting","Only after verification","Only once a week"]'::jsonb,1,'The platform prevents authors from voting on their own report.','published'),
  ('support_challenge','What happens if a report is rejected?','["All activity remains automatically qualifying","Some report-related points may be reversed under the rules","The report becomes an official poll","All voters are banned"]'::jsonb,1,'Some report-related points may be reversed if a report is rejected.','published'),
  ('support_challenge','Should a challenge include a clear reason?','["Yes","No","Only if anonymous","Only if the report has a photo"]'::jsonb,0,'A challenge must include a specific reason within the form’s stated limits.','published'),
  ('support_challenge','Is a support vote the same as independent fact-checking?','["Yes","No","Only for verified residents","Only for state-wide reports"]'::jsonb,1,'Support is a civic participation action, not independent verification.','published'),
  ('verification','What does locality verification establish?','["Your geographic eligibility for location-based participation","That every report you submit is true","Your government employment","Your voting preference"]'::jsonb,0,'Locality verification establishes geographic eligibility, not the accuracy of every report.','published'),
  ('verification','What does LGA verification confirm?','["Your Local Government Area","Your bank account","Your political party","Your age"]'::jsonb,0,'LGA verification confirms the declared Local Government Area.','published'),
  ('verification','What does Community verification confirm?','["A more specific locality","Your phone model","Your employment","Your preferred poll option"]'::jsonb,0,'Community verification confirms a more specific locality than LGA verification.','published'),
  ('verification','Does a verified badge mean every report by that member is verified?','["Yes","No","Only reports with photos","Only reports shared twice"]'::jsonb,1,'Account locality verification and report verification are different things.','published'),
  ('verification','What should your declared residence represent?','["Where you actually live","A location with more rewards","A popular state","A random address"]'::jsonb,0,'Use accurate residence information and do not claim a locality where you do not reside.','published'),
  ('verification','What may happen after saving a profile edit?','["Locality verification is cleared and must be requested again","All points are deleted","Your account becomes an admin","Nothing ever changes"]'::jsonb,0,'Saving a profile edit clears locality verification under the current profile rules.','published'),
  ('verification','How often are profile edits restricted?','["Every day","Once every 180 days","Every hour","Unlimited times"]'::jsonb,1,'Profile editing is subject to a 180-day restriction.','published'),
  ('verification','What should you do if automatic GPS verification cannot confirm your locality?','["Use the manual request instructions","Enter a false location","Create another account","Disable all security"]'::jsonb,0,'Follow the manual verification process if automatic GPS cannot confirm your location.','published'),
  ('verification','Does a failed GPS check automatically mean rejection?','["Yes","No","Only at night","Only on Android"]'::jsonb,1,'A failed GPS check does not by itself mean the account has been rejected.','published'),
  ('verification','Why does FixIt use locality verification for some actions?','["To apply geographic eligibility and scope rules","To reveal private ballot choices","To guarantee a report outcome","To assign political affiliation"]'::jsonb,0,'Locality verification helps enforce geographic participation rules.','published'),
  ('verification','Can a poll have a geographic scope?','["Yes, read its eligibility and scope","No polls have scope","Only after voting","Only for admins"]'::jsonb,0,'Read each poll’s displayed geographic scope and eligibility requirements.','published'),
  ('verification','Does verified locality prove the accuracy of every submitted report?','["Yes","No","Only if the user has a badge","Only if the user has many points"]'::jsonb,1,'Locality verification does not independently prove report accuracy.','published'),
  ('account_security','Should you share your FixIt password with another person?','["Yes, if trusted","No","Only with a referrer","Only in a report"]'::jsonb,1,'Keep your password private.','published'),
  ('account_security','What should you do if you forget your password?','["Use the official password reset flow","Send it to an admin in chat","Create multiple accounts","Post it publicly"]'::jsonb,0,'Use Forgot password and follow the secure reset link.','published'),
  ('account_security','What does two-factor authentication add?','["An additional account verification step","More report votes","A public profile","A referral code"]'::jsonb,0,'Two-factor authentication adds another layer of account security.','published'),
  ('account_security','Should you share an authentication code?','["No","Yes, with anyone claiming to help","Only on social media","Only when a poll closes"]'::jsonb,0,'Never disclose authentication codes or verification links.','published'),
  ('account_security','What is a safe response to an unexpected password-reset email?','["Check whether you requested it and do not share its link","Forward it to everyone","Post the link publicly","Ignore all account security"]'::jsonb,0,'Treat account recovery links as private security credentials.','published'),
  ('account_security','Why enable device screen lock?','["It helps protect access to your signed-in account","It awards points","It verifies locality","It publishes reports"]'::jsonb,0,'A device lock adds protection if someone else handles your phone.','published'),
  ('account_security','What should you do on a shared device after using FixIt?','["Sign out and avoid saving credentials","Leave the account open","Share the browser profile","Disable your password"]'::jsonb,0,'Sign out on shared devices and do not save credentials where others can access them.','published'),
  ('account_security','Can an admin legitimately ask for your password?','["No","Yes, every week","Only by email","Only for a badge"]'::jsonb,0,'Your password should never be shared with administrators or other users.','published'),
  ('account_security','What is the safest way to access FixIt?','["Use the official fixit9ja.org address","Follow unknown shortened links","Install files sent by strangers","Reuse a password from a public post"]'::jsonb,0,'Use the official FixIt website and verify the address.','published'),
  ('account_security','What should you do if you suspect unauthorised account access?','["Secure the account and use the official support channel","Share your password","Create a public post with your codes","Ignore it"]'::jsonb,0,'Protect your credentials and report suspected account compromise through official channels.','published'),
  ('account_security','Does a referral code replace account security?','["Yes","No","Only for verified accounts","Only for admins"]'::jsonb,1,'Referral codes identify referrals; they are not authentication credentials.','published'),
  ('account_security','Why should you use a unique password?','["To reduce the impact if another service is compromised","To earn a reward","To make reports public","To bypass 2FA"]'::jsonb,0,'A unique password prevents a breach elsewhere from automatically exposing your FixIt account.','published'),
  ('mock_polls','Are FixIt civic polls official government elections?','["Yes","No, they are platform exercises","Only when popular","Only when verified"]'::jsonb,1,'FixIt polls and mock elections are not official government elections.','published'),
  ('mock_polls','What do poll results represent?','["FixIt participant responses","Every Nigerian resident","Official election results","Government policy"]'::jsonb,0,'Poll results describe participation on FixIt, not the entire Nigerian population.','published'),
  ('mock_polls','Are individual ballot choices public?','["Yes","No, individual choices remain private","Only for admins","Only after closing"]'::jsonb,1,'Individual ballot choices remain private.','published'),
  ('mock_polls','Why might small poll groups be hidden?','["To protect privacy","To increase votes","To change the result","To promote a candidate"]'::jsonb,0,'Small demographic or geographic groups may be suppressed to protect privacy.','published'),
  ('mock_polls','What should you read before voting?','["Poll description, scope, dates and instructions","Only the poll title","Another user’s choice","A social media rumour"]'::jsonb,0,'Review the poll scope and dates before participating.','published'),
  ('mock_polls','Can you submit multiple ballots in one poll from one account?','["Yes","No, submit your own choice once","Only by refreshing","Only after sharing"]'::jsonb,1,'The platform protects against duplicate participation in a poll.','published'),
  ('mock_polls','What does a poll closing date tell you?','["When participation ends","When your account expires","When a report is verified","When a referral qualifies"]'::jsonb,0,'The closing date indicates when the poll stops accepting participation.','published'),
  ('mock_polls','Does a large FixIt poll result prove the national public opinion?','["Yes","No, it reflects FixIt participants","Only if shared widely","Only if admins agree"]'::jsonb,1,'FixIt poll results are not a representative survey of all Nigerians.','published'),
  ('mock_polls','Should you try to manipulate poll participation?','["No","Yes, with duplicate accounts","Only for mock elections","Only after closing"]'::jsonb,0,'Participate once and do not attempt to manipulate poll results.','published'),
  ('mock_polls','Can poll results be shared publicly?','["Yes, through the poll’s public share control where available","Never","Only with ballot choices exposed","Only by revealing voter identities"]'::jsonb,0,'Share the public poll link without exposing individual ballot choices.','published'),
  ('mock_polls','What does geographic scope determine?','["Which verified residents are eligible","Who can see passwords","How many badges exist","Whether a report is genuine"]'::jsonb,0,'The poll scope sets geographic eligibility for participation.','published'),
  ('mock_polls','Does voting in a FixIt mock poll cast a legal government ballot?','["Yes","No","Only for verified users","Only on election day"]'::jsonb,1,'A FixIt mock poll is a platform exercise and does not cast a legal ballot.','published');

COMMIT;
