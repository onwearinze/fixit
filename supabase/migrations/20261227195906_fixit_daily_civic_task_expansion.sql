-- FixIt: Daily Civic Tasks expansion and colourful rewards UI support.
-- Adds 11 tasks while preserving the existing global, random three-task WAT selection.
-- This migration is additive. It does not alter existing points or replay Batch 1.
BEGIN;

-- Private proof storage for authenticated page visits and video-guide completion.
CREATE TABLE IF NOT EXISTS private.fixit_daily_task_proofs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  local_date date NOT NULL,
  task_key text NOT NULL CHECK (task_key IN (
    'visit_about_page', 'open_explore', 'visit_complete_guide', 'watch_video_guide'
  )),
  proof_ref text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  completed_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, local_date, task_key, proof_ref)
);

CREATE INDEX IF NOT EXISTS fixit_daily_task_proofs_user_day_idx
  ON private.fixit_daily_task_proofs(user_id, local_date DESC, task_key);

CREATE TABLE IF NOT EXISTS private.fixit_daily_video_watch_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  guide_id uuid NOT NULL REFERENCES public.fixit_video_guides(id) ON DELETE CASCADE,
  local_date date NOT NULL,
  started_at timestamptz NOT NULL DEFAULT now(),
  duration_seconds integer,
  watched_seconds integer NOT NULL DEFAULT 0,
  completed_at timestamptz,
  UNIQUE (user_id, guide_id, local_date)
);

CREATE INDEX IF NOT EXISTS fixit_daily_video_watch_sessions_user_day_idx
  ON private.fixit_daily_video_watch_sessions(user_id, local_date DESC);

-- Date of birth is private account data; it is deliberately not added to public.profiles.
CREATE TABLE IF NOT EXISTS private.fixit_user_birth_dates (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  date_of_birth date NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

DO $$
DECLARE v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'fixit_daily_task_proofs',
    'fixit_daily_video_watch_sessions',
    'fixit_user_birth_dates'
  ] LOOP
    EXECUTE format('ALTER TABLE private.%I ENABLE ROW LEVEL SECURITY', v_table);
    EXECUTE format('REVOKE ALL ON TABLE private.%I FROM PUBLIC, anon, authenticated, service_role', v_table);
  END LOOP;
END;
$$;

-- Expand the allowed task keys without changing existing completion rows.
ALTER TABLE private.fixit_daily_civic_task_completions
  DROP CONSTRAINT IF EXISTS fixit_daily_civic_task_completions_task_key_check;
ALTER TABLE private.fixit_daily_civic_task_completions
  ADD CONSTRAINT fixit_daily_civic_task_completions_task_key_check
  CHECK (task_key IN (
    'referral_registration',
    'support_or_challenge_report',
    'share_report',
    'share_poll',
    'maintain_main_streak',
    'maintain_power_streak',
    'referred_user_locality_verification',
    'visit_about_page',
    'add_profile_image',
    'enable_push_notifications',
    'open_explore',
    'enable_two_factor_auth',
    'watch_video_guide',
    'visit_complete_guide',
    'get_locality_verified',
    'update_gender',
    'add_date_of_birth',
    'vote_in_poll'
  ));

-- New WAT-day selections use all 18 tasks. Existing stored selections are untouched.
CREATE OR REPLACE FUNCTION private.fixit_get_daily_civic_task_set(p_local_date date)
RETURNS text[]
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tasks text[];
BEGIN
  SELECT task_keys INTO v_tasks
  FROM private.fixit_daily_civic_task_sets
  WHERE local_date = p_local_date;

  IF FOUND THEN
    RETURN v_tasks;
  END IF;

  SELECT pg_catalog.array_agg(selected.task_key)
    INTO v_tasks
    FROM (
      SELECT pool.task_key
      FROM pg_catalog.unnest(ARRAY[
        'referral_registration',
        'support_or_challenge_report',
        'share_report',
        'share_poll',
        'maintain_main_streak',
        'maintain_power_streak',
        'referred_user_locality_verification',
        'visit_about_page',
        'add_profile_image',
        'enable_push_notifications',
        'open_explore',
        'enable_two_factor_auth',
        'watch_video_guide',
        'visit_complete_guide',
        'get_locality_verified',
        'update_gender',
        'add_date_of_birth',
        'vote_in_poll'
      ]::text[]) AS pool(task_key)
      WHERE (
        pool.task_key <> 'support_or_challenge_report'
        OR EXISTS (
          SELECT 1 FROM public.needs n
          WHERE n.status::text NOT IN ('rejected', 'duplicate', 'resolved', 'archived')
        )
      )
      AND (
        pool.task_key <> 'share_report'
        OR EXISTS (
          SELECT 1 FROM public.needs n
          WHERE n.share_token IS NOT NULL AND n.status::text <> 'archived'
        )
      )
      AND (
        pool.task_key <> 'share_poll'
        OR EXISTS (
          SELECT 1 FROM public.voting_polls p
          WHERE p.status = 'published' AND p.share_token IS NOT NULL
        )
      )
      AND (
        pool.task_key <> 'watch_video_guide'
        OR EXISTS (
          SELECT 1 FROM public.fixit_video_guides g WHERE g.is_published IS TRUE
        )
      )
      AND (
        pool.task_key <> 'vote_in_poll'
        OR EXISTS (
          SELECT 1 FROM public.voting_polls p
          WHERE p.status = 'published' AND p.starts_at <= now() AND p.ends_at > now()
        )
      )
      ORDER BY pg_catalog.gen_random_uuid()
      LIMIT 3
    ) AS selected;

  INSERT INTO private.fixit_daily_civic_task_sets(local_date, task_keys)
  VALUES (p_local_date, v_tasks)
  ON CONFLICT (local_date) DO NOTHING;

  SELECT task_keys INTO v_tasks
  FROM private.fixit_daily_civic_task_sets
  WHERE local_date = p_local_date;

  RETURN v_tasks;
END;
$$;

-- Completion remains server-validated and idempotent. Persistent account conditions
-- auto-complete whenever the corresponding task appears in the shared daily set.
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

-- Record authenticated page visits. Proofs are retained even if the task is not
-- selected today, so a visit earlier in the day can still count if the daily set
-- is generated later.
CREATE OR REPLACE FUNCTION public.record_daily_civic_page_visit(p_page_key text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_day date := private.fixit_wat_date();
  v_task_key text;
  v_points integer := 0;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Sign in to record this activity.'; END IF;

  v_task_key := CASE p_page_key
    WHEN 'about' THEN 'visit_about_page'
    WHEN 'explore' THEN 'open_explore'
    WHEN 'completeguide' THEN 'visit_complete_guide'
    ELSE NULL
  END;
  IF v_task_key IS NULL THEN RAISE EXCEPTION 'This page visit is not eligible for a Daily Civic Task.'; END IF;

  INSERT INTO private.fixit_daily_task_proofs(user_id, local_date, task_key, proof_ref, details)
  VALUES (v_user, v_day, v_task_key, p_page_key,
          pg_catalog.jsonb_build_object('page_key', p_page_key, 'timezone', 'Africa/Lagos'))
  ON CONFLICT (user_id, local_date, task_key, proof_ref) DO NOTHING;

  v_points := private.fixit_complete_daily_civic_task(v_user, v_task_key, NULL);
  RETURN pg_catalog.jsonb_build_object(
    'success', true,
    'completed', EXISTS (
      SELECT 1 FROM private.fixit_daily_civic_task_completions c
      WHERE c.user_id = v_user AND c.local_date = v_day AND c.task_key = v_task_key
    ),
    'points_awarded', v_points,
    'local_date', v_day
  );
END;
$$;
REVOKE ALL ON FUNCTION public.record_daily_civic_page_visit(text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.record_daily_civic_page_visit(text) TO authenticated;

-- A video session is created when a signed-in user opens a published guide.
CREATE OR REPLACE FUNCTION public.start_daily_civic_video_watch(p_guide_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_day date := private.fixit_wat_date();
  v_session uuid;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Sign in to track video-guide progress.'; END IF;
  IF p_guide_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.fixit_video_guides g
    WHERE g.id = p_guide_id AND g.is_published IS TRUE
  ) THEN
    RAISE EXCEPTION 'This video guide is not currently available.';
  END IF;

  INSERT INTO private.fixit_daily_video_watch_sessions(user_id, guide_id, local_date)
  VALUES (v_user, p_guide_id, v_day)
  ON CONFLICT (user_id, guide_id, local_date) DO NOTHING
  RETURNING id INTO v_session;

  IF v_session IS NULL THEN
    SELECT id INTO v_session
    FROM private.fixit_daily_video_watch_sessions
    WHERE user_id = v_user AND guide_id = p_guide_id AND local_date = v_day;
  END IF;

  RETURN (
    SELECT pg_catalog.jsonb_build_object(
      'session_id', s.id,
      'local_date', s.local_date,
      'watched_seconds', s.watched_seconds,
      'duration_seconds', s.duration_seconds,
      'completed', s.completed_at IS NOT NULL
    )
    FROM private.fixit_daily_video_watch_sessions s
    WHERE s.id = v_session
  );
END;
$$;
REVOKE ALL ON FUNCTION public.start_daily_civic_video_watch(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.start_daily_civic_video_watch(uuid) TO authenticated;

-- The Vimeo player reports cumulative watched content seconds. The server checks
-- the published guide, monotonic progress, a maximum 2x playback rate, and the
-- 80% threshold before creating a completion proof and awarding points.
CREATE OR REPLACE FUNCTION public.record_daily_civic_video_watch_progress(
  p_session_id uuid,
  p_watched_seconds integer,
  p_duration_seconds integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_day date := private.fixit_wat_date();
  v_session private.fixit_daily_video_watch_sessions%ROWTYPE;
  v_duration integer;
  v_watched integer;
  v_elapsed integer;
  v_complete boolean := false;
  v_points integer := 0;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Sign in to record video progress.'; END IF;
  IF p_session_id IS NULL OR p_watched_seconds IS NULL OR p_duration_seconds IS NULL
     OR p_duration_seconds < 1 OR p_duration_seconds > 28800
     OR p_watched_seconds < 0 OR p_watched_seconds > p_duration_seconds THEN
    RAISE EXCEPTION 'Invalid video progress.';
  END IF;

  SELECT * INTO v_session
  FROM private.fixit_daily_video_watch_sessions
  WHERE id = p_session_id AND user_id = v_user AND local_date = v_day
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'This video-watch session has expired. Reopen the guide.'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.fixit_video_guides g
    WHERE g.id = v_session.guide_id AND g.is_published IS TRUE
  ) THEN RAISE EXCEPTION 'This video guide is no longer published.'; END IF;

  IF v_session.duration_seconds IS NOT NULL
     AND abs(v_session.duration_seconds - p_duration_seconds) > greatest(3, ceil(v_session.duration_seconds * 0.02)::integer) THEN
    RAISE EXCEPTION 'The reported video duration changed unexpectedly.';
  END IF;

  v_duration := COALESCE(v_session.duration_seconds, p_duration_seconds);
  v_watched := greatest(v_session.watched_seconds, p_watched_seconds);
  v_elapsed := greatest(0, floor(extract(epoch FROM (now() - v_session.started_at)))::integer);

  IF v_watched > v_elapsed * 2 + 5 THEN
    RAISE EXCEPTION 'Video progress exceeds the supported playback rate.';
  END IF;

  v_complete := v_watched >= ceil(v_duration * 0.80)::integer
    AND v_elapsed >= ceil(v_duration * 0.40)::integer;

  UPDATE private.fixit_daily_video_watch_sessions
  SET duration_seconds = v_duration,
      watched_seconds = v_watched,
      completed_at = CASE WHEN v_complete THEN COALESCE(completed_at, now()) ELSE completed_at END
  WHERE id = p_session_id;

  IF v_complete THEN
    INSERT INTO private.fixit_daily_task_proofs(user_id, local_date, task_key, proof_ref, details)
    VALUES (
      v_user, v_day, 'watch_video_guide', v_session.guide_id::text,
      pg_catalog.jsonb_build_object(
        'guide_id', v_session.guide_id,
        'watched_seconds', v_watched,
        'duration_seconds', v_duration,
        'watched_percent', floor((v_watched::numeric / v_duration::numeric) * 100),
        'minimum_percent', 80,
        'timezone', 'Africa/Lagos'
      )
    )
    ON CONFLICT (user_id, local_date, task_key, proof_ref)
    DO UPDATE SET details = EXCLUDED.details;

    v_points := private.fixit_complete_daily_civic_task(v_user, 'watch_video_guide', v_session.guide_id);
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'success', true,
    'completed', v_complete,
    'points_awarded', v_points,
    'watched_percent', least(100, floor((v_watched::numeric / v_duration::numeric) * 100))
  );
END;
$$;
REVOKE ALL ON FUNCTION public.record_daily_civic_video_watch_progress(uuid, integer, integer) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.record_daily_civic_video_watch_progress(uuid, integer, integer) TO authenticated;

-- Private date-of-birth accessors. No public profile view or other user can read this value.
CREATE OR REPLACE FUNCTION public.get_my_date_of_birth()
RETURNS date
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_user uuid := auth.uid(); v_date date;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Sign in to view your date of birth.'; END IF;
  SELECT date_of_birth INTO v_date
  FROM private.fixit_user_birth_dates WHERE user_id = v_user;
  RETURN v_date;
END;
$$;
REVOKE ALL ON FUNCTION public.get_my_date_of_birth() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_my_date_of_birth() TO authenticated;

CREATE OR REPLACE FUNCTION public.set_my_date_of_birth(p_date_of_birth date)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Sign in to update your date of birth.'; END IF;
  IF p_date_of_birth IS NULL THEN
    DELETE FROM private.fixit_user_birth_dates WHERE user_id = v_user;
    RETURN;
  END IF;
  IF p_date_of_birth > (now() AT TIME ZONE 'Africa/Lagos')::date THEN
    RAISE EXCEPTION 'Date of birth cannot be in the future.';
  END IF;
  IF p_date_of_birth < DATE '1900-01-01' THEN
    RAISE EXCEPTION 'Enter a valid date of birth.';
  END IF;
  INSERT INTO private.fixit_user_birth_dates(user_id, date_of_birth, updated_at)
  VALUES (v_user, p_date_of_birth, now())
  ON CONFLICT (user_id) DO UPDATE
    SET date_of_birth = EXCLUDED.date_of_birth, updated_at = now();
  PERFORM private.fixit_complete_daily_civic_task(v_user, 'add_date_of_birth', NULL);
END;
$$;
REVOKE ALL ON FUNCTION public.set_my_date_of_birth(date) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.set_my_date_of_birth(date) TO authenticated;

-- A successful poll ballot also completes the selected Vote in a Poll task.
CREATE OR REPLACE FUNCTION private.fixit_reward_after_poll_vote_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM private.fixit_record_streak_activity(
    NEW.user_id, 'power', 'poll_vote', NEW.poll_id::text,
    pg_catalog.jsonb_build_object('poll_id', NEW.poll_id, 'candidate_id', NEW.candidate_id)
  );
  PERFORM private.fixit_complete_daily_civic_task(
    NEW.user_id, 'vote_in_poll', NEW.poll_id
  );
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.fixit_reward_after_poll_vote_insert()
  FROM PUBLIC, anon, authenticated, service_role;
DROP TRIGGER IF EXISTS fixit_reward_power_streak_poll_vote ON public.voting_ballots;
CREATE TRIGGER fixit_reward_power_streak_poll_vote
AFTER INSERT ON public.voting_ballots
FOR EACH ROW EXECUTE FUNCTION private.fixit_reward_after_poll_vote_insert();

-- Refresh the user's task descriptions and automatically award selected tasks
-- whose persistent account conditions are already satisfied.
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

COMMIT;
