-- FixIt Batch 1: database foundation and reward integrity.
-- WAT is the authoritative reward calendar: Africa/Lagos.
-- The existing community_points_ledger remains the points source of truth.
-- This migration does not enable any Solana/token functionality.

CREATE SCHEMA IF NOT EXISTS private;

-- ---------------------------------------------------------------------------
-- Feature switches. These are visible in the existing AAL2-protected rewards
-- administration screen and changes are recorded by set_fixit_feature_flag().
-- ---------------------------------------------------------------------------
INSERT INTO public.fixit_feature_flags
  (key, label, description, enabled, sensitive, implementation_ready)
VALUES
  ('main_streak_rewards_enabled', 'Main Streak rewards',
   'Track the existing five-point daily claim as the Main Streak and award its milestones. Disabling this does not disable the daily five-point claim.',
   true, true, true),
  ('power_streak_rewards_enabled', 'Power Streak rewards',
   'Track successful report support/challenges, active-poll votes and successful referral registrations as a separate daily streak.',
   true, true, true),
  ('daily_civic_tasks_enabled', 'Daily Civic Tasks',
   'Publish the same three server-selected civic tasks to every user for each WAT calendar day and award validated completion points.',
   true, true, true)
ON CONFLICT (key) DO UPDATE
SET label = EXCLUDED.label,
    description = EXCLUDED.description,
    implementation_ready = true;

-- ---------------------------------------------------------------------------
-- Private reward event and state tables.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS private.fixit_reward_activity_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  activity_type text NOT NULL CHECK (activity_type IN (
    'main_daily_claim',
    'report_vote',
    'poll_vote',
    'referral_registration',
    'share_report',
    'share_poll',
    'referred_user_verified'
  )),
  activity_ref text NOT NULL,
  local_date date NOT NULL,
  occurred_at timestamptz NOT NULL DEFAULT now(),
  related_user_id uuid,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  CONSTRAINT fixit_reward_activity_events_once_per_source_day
    UNIQUE (user_id, activity_type, activity_ref, local_date)
);

CREATE INDEX IF NOT EXISTS fixit_reward_activity_events_user_day_idx
  ON private.fixit_reward_activity_events(user_id, local_date DESC, activity_type);

CREATE TABLE IF NOT EXISTS private.fixit_user_streaks (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  streak_type text NOT NULL CHECK (streak_type IN ('main', 'power')),
  current_streak integer NOT NULL DEFAULT 0 CHECK (current_streak >= 0),
  longest_streak integer NOT NULL DEFAULT 0 CHECK (longest_streak >= 0),
  last_activity_date date,
  cycle_started_on date,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, streak_type)
);

CREATE TABLE IF NOT EXISTS private.fixit_streak_milestone_awards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  streak_type text NOT NULL CHECK (streak_type IN ('main', 'power')),
  cycle_started_on date NOT NULL,
  milestone_days integer NOT NULL CHECK (milestone_days >= 1),
  points_awarded integer NOT NULL CHECK (points_awarded > 0),
  local_date date NOT NULL,
  ledger_id uuid,
  awarded_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fixit_streak_milestone_once_per_cycle
    UNIQUE (user_id, streak_type, cycle_started_on, milestone_days)
);

CREATE TABLE IF NOT EXISTS private.fixit_daily_main_claims (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  local_date date NOT NULL,
  ledger_id uuid NOT NULL,
  claimed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, local_date),
  UNIQUE (ledger_id)
);

CREATE TABLE IF NOT EXISTS private.fixit_daily_civic_task_sets (
  local_date date PRIMARY KEY,
  task_keys text[] NOT NULL CHECK (cardinality(task_keys) = 3),
  generated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS private.fixit_daily_civic_task_completions (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  local_date date NOT NULL,
  task_key text NOT NULL CHECK (task_key IN (
    'referral_registration',
    'support_or_challenge_report',
    'share_report',
    'share_poll',
    'maintain_main_streak',
    'maintain_power_streak',
    'referred_user_locality_verification'
  )),
  points_awarded integer NOT NULL CHECK (points_awarded BETWEEN 1 AND 3),
  source_ref text,
  completed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, local_date, task_key)
);

-- Immutable snapshots of all reward-ledger mutations. The existing points
-- ledger remains authoritative; this private history is its audit trail.
CREATE TABLE IF NOT EXISTS private.fixit_reward_history (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ledger_id uuid NOT NULL,
  user_id uuid,
  ledger_action text NOT NULL CHECK (ledger_action IN (
    'backfill_snapshot', 'insert', 'update', 'delete'
  )),
  event_type text NOT NULL,
  points integer NOT NULL,
  idempotency_key text NOT NULL,
  row_snapshot jsonb NOT NULL,
  previous_snapshot jsonb,
  captured_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS fixit_reward_history_user_time_idx
  ON private.fixit_reward_history(user_id, captured_at DESC);

DO $$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'fixit_reward_activity_events',
    'fixit_user_streaks',
    'fixit_streak_milestone_awards',
    'fixit_daily_main_claims',
    'fixit_daily_civic_task_sets',
    'fixit_daily_civic_task_completions',
    'fixit_reward_history'
  ]
  LOOP
    EXECUTE format('ALTER TABLE private.%I ENABLE ROW LEVEL SECURITY', v_table);
    EXECUTE format('REVOKE ALL ON TABLE private.%I FROM PUBLIC, anon, authenticated, service_role', v_table);
  END LOOP;
END;
$$;

-- Snapshot the existing ledger before enabling the history trigger. Historical
-- snapshots are informational; they do not create new points or alter balances.
INSERT INTO private.fixit_reward_history
  (ledger_id, user_id, ledger_action, event_type, points, idempotency_key, row_snapshot, captured_at)
SELECT l.id, l.user_id, 'backfill_snapshot', l.event_type, l.points,
       l.idempotency_key, to_jsonb(l), l.created_at
FROM public.community_points_ledger l;

-- Preserve existing daily claims as unique user/WAT-date claims.
INSERT INTO private.fixit_daily_main_claims(user_id, local_date, ledger_id, claimed_at)
SELECT l.user_id,
       COALESCE(NULLIF(l.details->>'local_date', '')::date,
                (l.created_at AT TIME ZONE 'Africa/Lagos')::date),
       l.id,
       l.created_at
FROM public.community_points_ledger l
WHERE l.event_type = 'daily_visit'
ON CONFLICT DO NOTHING;

-- ---------------------------------------------------------------------------
-- WAT date helper and immutable reward-ledger history capture.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fixit_wat_date()
RETURNS date
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT (pg_catalog.now() AT TIME ZONE 'Africa/Lagos')::date;
$$;
REVOKE ALL ON FUNCTION private.fixit_wat_date() FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.capture_fixit_reward_history()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_row jsonb;
  v_previous jsonb;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_row := pg_catalog.to_jsonb(OLD);
    INSERT INTO private.fixit_reward_history
      (ledger_id, user_id, ledger_action, event_type, points, idempotency_key, row_snapshot, previous_snapshot)
    VALUES
      (OLD.id, OLD.user_id, 'delete', OLD.event_type, OLD.points, OLD.idempotency_key, v_row, NULL);
    RETURN OLD;
  ELSIF TG_OP = 'UPDATE' THEN
    v_row := pg_catalog.to_jsonb(NEW);
    v_previous := pg_catalog.to_jsonb(OLD);
    INSERT INTO private.fixit_reward_history
      (ledger_id, user_id, ledger_action, event_type, points, idempotency_key, row_snapshot, previous_snapshot)
    VALUES
      (NEW.id, NEW.user_id, 'update', NEW.event_type, NEW.points, NEW.idempotency_key, v_row, v_previous);
    RETURN NEW;
  ELSE
    v_row := pg_catalog.to_jsonb(NEW);
    INSERT INTO private.fixit_reward_history
      (ledger_id, user_id, ledger_action, event_type, points, idempotency_key, row_snapshot, previous_snapshot)
    VALUES
      (NEW.id, NEW.user_id, 'insert', NEW.event_type, NEW.points, NEW.idempotency_key, v_row, NULL);
    RETURN NEW;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION private.capture_fixit_reward_history() FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS fixit_capture_reward_history ON public.community_points_ledger;
CREATE TRIGGER fixit_capture_reward_history
AFTER INSERT OR UPDATE OR DELETE ON public.community_points_ledger
FOR EACH ROW EXECUTE FUNCTION private.capture_fixit_reward_history();

-- Account deletion anonymises private reward-history identifiers after ledger
-- cascade events have been captured. The audit snapshot remains immutable apart
-- from this required privacy scrub.
CREATE OR REPLACE FUNCTION private.anonymize_fixit_reward_history_on_user_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE private.fixit_reward_activity_events
     SET related_user_id = NULL,
         details = details - 'referred_user_id',
         activity_ref = CASE
           WHEN activity_type = 'referred_user_verified'
             AND activity_ref = OLD.id::text
             THEN 'deleted:' || id::text
           ELSE activity_ref
         END
   WHERE related_user_id = OLD.id
      OR details->>'referred_user_id' = OLD.id::text
      OR (activity_type = 'referred_user_verified' AND activity_ref = OLD.id::text);

  UPDATE private.fixit_reward_history
     SET user_id = CASE
           WHEN user_id = OLD.id OR row_snapshot->>'user_id' = OLD.id::text THEN NULL
           ELSE user_id
         END,
         idempotency_key = CASE
           WHEN user_id = OLD.id OR row_snapshot->>'user_id' = OLD.id::text
                OR previous_snapshot->>'user_id' = OLD.id::text
             THEN pg_catalog.replace(idempotency_key, OLD.id::text, '[deleted]')
           ELSE idempotency_key
         END,
         row_snapshot = CASE
           WHEN row_snapshot->>'user_id' = OLD.id::text
             THEN row_snapshot - 'user_id' - 'related_user_id'
           WHEN row_snapshot->>'related_user_id' = OLD.id::text
             THEN row_snapshot - 'related_user_id'
           ELSE row_snapshot
         END,
         previous_snapshot = CASE
           WHEN previous_snapshot->>'user_id' = OLD.id::text
             THEN previous_snapshot - 'user_id' - 'related_user_id'
           WHEN previous_snapshot->>'related_user_id' = OLD.id::text
             THEN previous_snapshot - 'related_user_id'
           ELSE previous_snapshot
         END
   WHERE user_id = OLD.id
      OR row_snapshot->>'user_id' = OLD.id::text
      OR row_snapshot->>'related_user_id' = OLD.id::text
      OR previous_snapshot->>'user_id' = OLD.id::text
      OR previous_snapshot->>'related_user_id' = OLD.id::text;
  RETURN OLD;
END;
$$;
REVOKE ALL ON FUNCTION private.anonymize_fixit_reward_history_on_user_delete()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS fixit_anonymize_reward_history_user_delete ON auth.users;
CREATE TRIGGER fixit_anonymize_reward_history_user_delete
AFTER DELETE ON auth.users
FOR EACH ROW EXECUTE FUNCTION private.anonymize_fixit_reward_history_on_user_delete();

-- ---------------------------------------------------------------------------
-- Streak milestone awards and streak-state transitions.
-- Main and Power Streaks are independent and use the same milestone schedule.
-- A missed WAT day resets the next activity to day one; no grace or repair.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fixit_award_streak_milestone(
  p_user_id uuid,
  p_streak_type text,
  p_cycle_started_on date,
  p_milestone_days integer,
  p_local_date date
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_points integer;
  v_award_id uuid;
  v_ledger_id uuid;
  v_event_type text;
  v_key text;
BEGIN
  v_points := CASE
    WHEN p_milestone_days = 7 THEN 20
    WHEN p_milestone_days = 14 THEN 45
    WHEN p_milestone_days = 30 THEN 100
    WHEN p_milestone_days = 60 THEN 200
    WHEN p_milestone_days = 90 THEN 300
    WHEN p_milestone_days = 365 THEN 365
    WHEN p_milestone_days >= 120 AND p_milestone_days % 30 = 0 THEN 100
    ELSE 0
  END;

  IF v_points = 0 THEN
    RETURN 0;
  END IF;

  v_event_type := CASE
    WHEN p_streak_type = 'main' THEN 'main_streak_milestone'
    ELSE 'power_streak_milestone'
  END;
  v_key := 'fixit-streak:' || p_streak_type || ':' || p_user_id::text || ':' ||
           p_cycle_started_on::text || ':' || p_milestone_days::text;

  INSERT INTO private.fixit_streak_milestone_awards
    (user_id, streak_type, cycle_started_on, milestone_days, points_awarded, local_date)
  VALUES
    (p_user_id, p_streak_type, p_cycle_started_on, p_milestone_days, v_points, p_local_date)
  ON CONFLICT (user_id, streak_type, cycle_started_on, milestone_days) DO NOTHING
  RETURNING id INTO v_award_id;

  IF v_award_id IS NULL THEN
    RETURN 0;
  END IF;

  INSERT INTO public.community_points_ledger
    (user_id, points, event_type, idempotency_key, details)
  VALUES
    (p_user_id, v_points, v_event_type, v_key,
     pg_catalog.jsonb_build_object(
       'qualification', 'automatic',
       'reason', 'streak_milestone',
       'streak_type', p_streak_type,
       'cycle_started_on', p_cycle_started_on,
       'milestone_days', p_milestone_days,
       'local_date', p_local_date,
       'timezone', 'Africa/Lagos'
     ))
  ON CONFLICT (idempotency_key) DO NOTHING
  RETURNING id INTO v_ledger_id;

  UPDATE private.fixit_streak_milestone_awards
  SET ledger_id = v_ledger_id
  WHERE id = v_award_id;

  RETURN CASE WHEN v_ledger_id IS NULL THEN 0 ELSE v_points END;
END;
$$;
REVOKE ALL ON FUNCTION private.fixit_award_streak_milestone(uuid, text, date, integer, date)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.fixit_record_streak_activity(
  p_user_id uuid,
  p_streak_type text,
  p_activity_type text,
  p_activity_ref text,
  p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_day date := private.fixit_wat_date();
  v_event_id uuid;
  v_streak private.fixit_user_streaks%ROWTYPE;
  v_next integer;
  v_cycle_start date;
BEGIN
  IF p_user_id IS NULL
     OR p_streak_type IS NULL
     OR p_streak_type NOT IN ('main', 'power')
     OR p_activity_type IS NULL
     OR p_activity_ref IS NULL THEN
    RETURN 0;
  END IF;

  IF p_streak_type = 'main'
     AND NOT EXISTS (
       SELECT 1 FROM public.fixit_feature_flags
       WHERE key = 'main_streak_rewards_enabled' AND enabled
     ) THEN
    RETURN 0;
  END IF;

  IF p_streak_type = 'power'
     AND NOT EXISTS (
       SELECT 1 FROM public.fixit_feature_flags
       WHERE key = 'power_streak_rewards_enabled' AND enabled
     ) THEN
    RETURN 0;
  END IF;

  INSERT INTO private.fixit_reward_activity_events
    (user_id, activity_type, activity_ref, local_date, details)
  VALUES
    (p_user_id, p_activity_type, p_activity_ref, v_day, COALESCE(p_details, '{}'::jsonb))
  ON CONFLICT (user_id, activity_type, activity_ref, local_date) DO NOTHING
  RETURNING id INTO v_event_id;

  IF v_event_id IS NULL THEN
    SELECT current_streak INTO v_next
    FROM private.fixit_user_streaks
    WHERE user_id = p_user_id AND streak_type = p_streak_type;
    RETURN COALESCE(v_next, 0);
  END IF;

  INSERT INTO private.fixit_user_streaks
    (user_id, streak_type, current_streak, longest_streak, last_activity_date, cycle_started_on)
  VALUES
    (p_user_id, p_streak_type, 1, 1, v_day, v_day)
  ON CONFLICT (user_id, streak_type) DO NOTHING;

  SELECT *
    INTO v_streak
    FROM private.fixit_user_streaks
   WHERE user_id = p_user_id AND streak_type = p_streak_type
   FOR UPDATE;

  IF v_streak.last_activity_date = v_day THEN
    RETURN v_streak.current_streak;
  ELSIF v_streak.last_activity_date = v_day - 1 THEN
    v_next := v_streak.current_streak + 1;
    v_cycle_start := COALESCE(v_streak.cycle_started_on, v_day);
  ELSIF v_streak.last_activity_date < v_day - 1 THEN
    v_next := 1;
    v_cycle_start := v_day;
  ELSE
    RETURN v_streak.current_streak;
  END IF;

  UPDATE private.fixit_user_streaks
     SET current_streak = v_next,
         longest_streak = GREATEST(longest_streak, v_next),
         last_activity_date = v_day,
         cycle_started_on = v_cycle_start,
         updated_at = pg_catalog.now()
   WHERE user_id = p_user_id AND streak_type = p_streak_type;

  PERFORM private.fixit_award_streak_milestone(
    p_user_id, p_streak_type, v_cycle_start, v_next, v_day
  );

  RETURN v_next;
END;
$$;
REVOKE ALL ON FUNCTION private.fixit_record_streak_activity(uuid, text, text, text, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Daily Civic Tasks: one global random set of three tasks per WAT date.
-- The unspecified "other platform activity" category is intentionally excluded
-- until the user defines the activity and its server-side proof.
-- ---------------------------------------------------------------------------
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
        'referred_user_locality_verification'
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
REVOKE ALL ON FUNCTION private.fixit_get_daily_civic_task_set(date)
  FROM PUBLIC, anon, authenticated, service_role;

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

REVOKE ALL ON FUNCTION private.fixit_complete_daily_civic_task(uuid, text, uuid)
  FROM PUBLIC, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Server-side event capture. Only committed database actions create streak
-- evidence; reports submitted and share events never count toward Power Streak.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fixit_reward_after_need_vote_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM private.fixit_record_streak_activity(
    NEW.user_id, 'power', 'report_vote', NEW.need_id::text,
    pg_catalog.jsonb_build_object('need_id', NEW.need_id, 'vote', NEW.vote::text)
  );
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.fixit_reward_after_need_vote_insert()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS fixit_reward_power_streak_need_vote ON public.need_votes;
CREATE TRIGGER fixit_reward_power_streak_need_vote
AFTER INSERT ON public.need_votes
FOR EACH ROW EXECUTE FUNCTION private.fixit_reward_after_need_vote_insert();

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
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.fixit_reward_after_poll_vote_insert()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS fixit_reward_power_streak_poll_vote ON public.voting_ballots;
CREATE TRIGGER fixit_reward_power_streak_poll_vote
AFTER INSERT ON public.voting_ballots
FOR EACH ROW EXECUTE FUNCTION private.fixit_reward_after_poll_vote_insert();

CREATE OR REPLACE FUNCTION private.fixit_reward_after_referral_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_verified boolean;
  v_level text;
  v_status text;
BEGIN
  IF NEW.referrer_id IS NOT NULL AND NEW.referred_user_id IS NOT NULL THEN
    PERFORM private.fixit_record_streak_activity(
      NEW.referrer_id, 'power', 'referral_registration', NEW.id::text,
      pg_catalog.jsonb_build_object('referral_id', NEW.id, 'referred_user_id', NEW.referred_user_id)
    );

    SELECT p.locality_verified, p.locality_verification_level::text, r.status::text
      INTO v_verified, v_level, v_status
    FROM public.profiles p
    JOIN public.fixit_referrals r ON r.id = NEW.id
    WHERE p.id = NEW.referred_user_id;

    IF COALESCE(v_verified, false)
       AND v_level IN ('lga', 'community')
       AND v_status IS DISTINCT FROM 'revoked' THEN
      INSERT INTO private.fixit_reward_activity_events
        (user_id, activity_type, activity_ref, local_date, related_user_id, details)
      VALUES
        (NEW.referrer_id, 'referred_user_verified', NEW.referred_user_id::text,
         private.fixit_wat_date(), NEW.referred_user_id,
         pg_catalog.jsonb_build_object('referral_id', NEW.id, 'referred_user_id', NEW.referred_user_id))
      ON CONFLICT (user_id, activity_type, activity_ref, local_date) DO NOTHING;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.fixit_reward_after_referral_insert()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS fixit_reward_power_streak_referral ON public.fixit_referrals;
CREATE TRIGGER fixit_reward_power_streak_referral
AFTER INSERT ON public.fixit_referrals
FOR EACH ROW EXECUTE FUNCTION private.fixit_reward_after_referral_insert();

CREATE OR REPLACE FUNCTION private.fixit_reward_after_locality_verification()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_referral record;
BEGIN
  IF NEW.locality_verified IS TRUE
     AND NEW.locality_verification_level IN ('lga', 'community')
     AND (
       OLD.locality_verified IS DISTINCT FROM NEW.locality_verified
       OR OLD.locality_verification_level IS DISTINCT FROM NEW.locality_verification_level
     ) THEN
    FOR v_referral IN
      SELECT r.referrer_id, r.id AS referral_id
      FROM public.fixit_referrals r
      WHERE r.referred_user_id = NEW.id
        AND r.referrer_id IS NOT NULL
        AND r.status::text <> 'revoked'
    LOOP
      INSERT INTO private.fixit_reward_activity_events
        (user_id, activity_type, activity_ref, local_date, related_user_id, details)
      VALUES
        (v_referral.referrer_id, 'referred_user_verified', NEW.id::text,
         private.fixit_wat_date(), NEW.id,
         pg_catalog.jsonb_build_object('referral_id', v_referral.referral_id, 'referred_user_id', NEW.id))
      ON CONFLICT (user_id, activity_type, activity_ref, local_date) DO NOTHING;
    END LOOP;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.fixit_reward_after_locality_verification()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS fixit_reward_referred_user_verified ON public.profiles;
CREATE TRIGGER fixit_reward_referred_user_verified
AFTER UPDATE OF locality_verified, locality_verification_level ON public.profiles
FOR EACH ROW EXECUTE FUNCTION private.fixit_reward_after_locality_verification();

-- ---------------------------------------------------------------------------
-- Daily Civic Task completion RPC for share actions. The server validates the
-- public report/poll and selected task. A completed native share-sheet handoff
-- or successful clipboard copy is the recorded app action; recipient delivery
-- or opening cannot be proven by browser sharing APIs.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_daily_civic_share(
  p_task_key text,
  p_source_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_day date := private.fixit_wat_date();
  v_task_set text[];
  v_inserted uuid;
  v_points integer;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Sign in to record a civic share.';
  END IF;

  IF p_source_id IS NULL OR p_task_key IS NULL OR p_task_key NOT IN ('share_report', 'share_poll') THEN
    RAISE EXCEPTION 'Select a valid report or poll to share.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.fixit_feature_flags
    WHERE key = 'daily_civic_tasks_enabled' AND enabled
  ) THEN
    RETURN pg_catalog.jsonb_build_object('success', false, 'message', 'Daily Civic Tasks are currently paused.');
  END IF;

  v_task_set := private.fixit_get_daily_civic_task_set(v_day);
  IF NOT (p_task_key = ANY(v_task_set)) THEN
    RETURN pg_catalog.jsonb_build_object('success', true, 'completed', false, 'points_awarded', 0);
  END IF;

  IF p_task_key = 'share_report' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.needs n
      WHERE n.id = p_source_id AND n.share_token IS NOT NULL
        AND n.status::text <> 'archived'
    ) THEN
      RAISE EXCEPTION 'This report is not available for sharing.';
    END IF;
  ELSE
    IF NOT EXISTS (
      SELECT 1 FROM public.voting_polls p
      WHERE p.id = p_source_id AND p.share_token IS NOT NULL
        AND p.status = 'published'
    ) THEN
      RAISE EXCEPTION 'This poll is not available for sharing.';
    END IF;
  END IF;

  INSERT INTO private.fixit_reward_activity_events
    (user_id, activity_type, activity_ref, local_date, details)
  VALUES
    (v_user, p_task_key, p_source_id::text, v_day,
     pg_catalog.jsonb_build_object('source_id', p_source_id, 'share_action', 'native_share_or_clipboard'))
  ON CONFLICT (user_id, activity_type, activity_ref, local_date) DO NOTHING
  RETURNING id INTO v_inserted;

  v_points := private.fixit_complete_daily_civic_task(v_user, p_task_key, p_source_id);

  RETURN pg_catalog.jsonb_build_object(
    'success', true,
    'completed', v_points > 0 OR EXISTS (
      SELECT 1 FROM private.fixit_daily_civic_task_completions c
      WHERE c.user_id = v_user AND c.local_date = v_day AND c.task_key = p_task_key
    ),
    'points_awarded', v_points
  );
END;
$$;
REVOKE ALL ON FUNCTION public.record_daily_civic_share(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_daily_civic_share(text, uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- Preserve the five-point Main Streak claim, add the unique daily-claim record,
-- and keep the existing one-day Christmas bonus behavior intact.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.claim_daily_visit_points()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_day date := private.fixit_wat_date();
  v_key text;
  v_ledger_id uuid;
  v_claim_user uuid;
  v_bonus_inserted integer := 0;
  v_bonus_id uuid;
  v_in_window boolean;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Sign in to receive your daily FixIt participation reward.';
  END IF;

  v_key := 'daily-visit:' || v_user::text || ':' || v_day::text;

  INSERT INTO public.community_points_ledger
    (user_id, points, event_type, idempotency_key, details)
  VALUES
    (v_user, 5, 'daily_visit', v_key,
     pg_catalog.jsonb_build_object(
       'qualification', 'automatic',
       'reason', 'daily_site_visit',
       'local_date', v_day,
       'timezone', 'Africa/Lagos'
     ))
  ON CONFLICT (idempotency_key) DO NOTHING
  RETURNING id INTO v_ledger_id;

  IF v_ledger_id IS NULL THEN
    RETURN pg_catalog.jsonb_build_object(
      'success', true,
      'awarded', false,
      'points', 0,
      'local_date', v_day,
      'message', 'Your daily FixIt points have already been claimed today.'
    );
  END IF;

  INSERT INTO private.fixit_daily_main_claims(user_id, local_date, ledger_id)
  VALUES (v_user, v_day, v_ledger_id)
  ON CONFLICT (user_id, local_date) DO NOTHING
  RETURNING user_id INTO v_claim_user;

  IF v_claim_user IS NULL THEN
    RAISE EXCEPTION 'A daily Main Streak claim already exists for this WAT date.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.fixit_feature_flags
    WHERE key = 'main_streak_rewards_enabled' AND enabled
  ) THEN
    PERFORM private.fixit_record_streak_activity(
      v_user, 'main', 'main_daily_claim', v_day::text,
      pg_catalog.jsonb_build_object('local_date', v_day, 'points', 5)
    );
  END IF;

  v_in_window := v_day = DATE '2026-12-25';

  IF v_in_window THEN
    INSERT INTO public.community_points_ledger
      (user_id, points, event_type, idempotency_key, details)
    VALUES
      (v_user, 50, 'christmas_bonus',
       'christmas-daily-claim-2026:' || v_user::text,
       pg_catalog.jsonb_build_object(
         'qualification', 'automatic',
         'reason', 'christmas_daily_claim_gift',
         'local_date', v_day,
         'timezone', 'Africa/Lagos',
         'campaign', 'christmas-2026'
       ))
    ON CONFLICT (idempotency_key) DO NOTHING
    RETURNING id INTO v_bonus_id;

    IF v_bonus_id IS NOT NULL THEN
      v_bonus_inserted := 1;
      PERFORM public.enqueue_fixit_push_event(
        v_user,
        'A Christmas gift from FixIt',
        'Merry Christmas! 50 bonus qualifying points have been added to your account. Stay active and keep making your community count.',
        'christmas-gift-2026:' || v_user::text,
        'https://fixit9ja.org/'
      );
    END IF;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'success', true,
    'awarded', true,
    'points', 5,
    'christmas_bonus', CASE WHEN v_bonus_inserted = 1 THEN 50 ELSE 0 END,
    'local_date', v_day,
    'message', CASE
      WHEN v_bonus_inserted = 1 THEN 'Merry Christmas! You earned 5 daily qualifying points and a 50-point Christmas gift!'
      ELSE 'You earned 5 qualifying FixIt points for today. Thank you for showing up!'
    END
  );
END;
$$;
REVOKE ALL ON FUNCTION public.claim_daily_visit_points() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_daily_visit_points() TO authenticated;

-- ---------------------------------------------------------------------------
-- One report vote per user/report. Switching a support/challenge vote is not
-- allowed; only the first successful vote can create Power Streak activity.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cast_need_vote(
  p_need_id uuid,
  p_vote_type public.vote_type,
  p_reason text DEFAULT NULL,
  p_challenger_public boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  prof public.profiles%ROWTYPE;
  n public.needs%ROWTYPE;
  previous_vote public.vote_type;
  v_weight integer := 1;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in to vote.';
  END IF;

  SELECT * INTO prof
  FROM public.profiles
  WHERE id = auth.uid();

  IF NOT FOUND OR NOT prof.locality_verified THEN
    RAISE EXCEPTION 'Your locality must be verified before voting.';
  END IF;

  SELECT * INTO n
  FROM public.needs
  WHERE id = p_need_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'This report could not be found.';
  END IF;

  IF n.status::text IN ('rejected', 'duplicate', 'resolved', 'archived') THEN
    RAISE EXCEPTION 'Voting is closed for this report.';
  END IF;

  IF n.reporter_id = auth.uid() THEN
    RAISE EXCEPTION 'You cannot vote on your own report.';
  END IF;

  IF lower(trim(prof.state)) <> lower(trim(n.state)) THEN
    RAISE EXCEPTION 'Only verified residents of the affected state can participate in this report.';
  END IF;

  IF n.report_mode = 'outside_verified_locality' THEN
    IF n.locality_scope = 'lga'
       AND lower(trim(prof.lga)) <> lower(trim(n.lga)) THEN
      RAISE EXCEPTION 'This report is limited to verified residents of the affected LGA.';
    END IF;
    IF n.locality_scope = 'community'
       AND (prof.locality_verification_level <> 'community'
         OR lower(trim(prof.lga)) <> lower(trim(n.lga))
         OR lower(trim(prof.community)) <> lower(trim(n.community))) THEN
      RAISE EXCEPTION 'This report is limited to community-verified residents of the affected community.';
    END IF;
    IF prof.locality_verification_level = 'community'
       AND lower(trim(prof.lga)) = lower(trim(n.lga))
       AND lower(trim(prof.community)) = lower(trim(n.community)) THEN
      v_weight := 3;
    END IF;
  ELSE
    IF n.locality_scope = 'lga'
       AND lower(trim(prof.lga)) <> lower(trim(n.lga)) THEN
      RAISE EXCEPTION 'Only verified residents of the affected LGA can vote on this report.';
    END IF;
    IF n.locality_scope = 'community'
       AND (prof.locality_verification_level <> 'community'
         OR lower(trim(prof.lga)) <> lower(trim(n.lga))
         OR lower(trim(prof.community)) <> lower(trim(n.community))) THEN
      RAISE EXCEPTION 'Only community-verified residents of the affected community can vote on this report.';
    END IF;
  END IF;

  IF p_vote_type = 'challenge'
     AND (p_reason IS NULL OR length(trim(p_reason)) NOT BETWEEN 30 AND 150) THEN
    RAISE EXCEPTION 'A challenge reason must contain between 30 and 150 characters.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.need_challenges
    WHERE need_id = p_need_id AND user_id = auth.uid()
  ) THEN
    RAISE EXCEPTION 'You have already submitted a challenge on this report. Your action is final.';
  END IF;

  SELECT vote INTO previous_vote
  FROM public.need_votes
  WHERE need_id = p_need_id AND user_id = auth.uid()
  FOR UPDATE;

  IF FOUND THEN
    RAISE EXCEPTION 'Your report vote is final and cannot be changed. Each account may support or challenge a report only once.';
  END IF;

  INSERT INTO public.need_votes(need_id, user_id, vote, support_weight)
  VALUES (
    p_need_id,
    auth.uid(),
    p_vote_type,
    CASE WHEN p_vote_type = 'support' THEN v_weight ELSE 1 END
  );

  IF p_vote_type = 'challenge' THEN
    INSERT INTO public.need_challenges(need_id, user_id, reason, is_public)
    VALUES (p_need_id, auth.uid(), trim(p_reason), false);
  END IF;

  IF p_vote_type = 'support' THEN
    PERFORM public.add_community_points(
      auth.uid(), 3, 'support_given', p_need_id, n.reporter_id,
      'support-given:' || p_need_id::text || ':' || auth.uid()::text,
      pg_catalog.jsonb_build_object('description', 'Supported a community report')
    );
    PERFORM public.add_community_points(
      n.reporter_id, 1, 'support_received', p_need_id, auth.uid(),
      'support-received:' || p_need_id::text || ':' || auth.uid()::text,
      pg_catalog.jsonb_build_object('description', 'Received community support')
    );
  ELSE
    PERFORM public.add_community_points(
      auth.uid(), 1, 'challenge_submitted', p_need_id, n.reporter_id,
      'challenge-submitted:' || p_need_id::text || ':' || auth.uid()::text,
      pg_catalog.jsonb_build_object('description', 'Submitted a report challenge')
    );
  END IF;

  IF p_vote_type = 'challenge'
     AND (
       SELECT count(*)
       FROM public.need_challenges
       WHERE user_id = auth.uid()
         AND created_at > pg_catalog.now() - interval '1 hour'
     ) >= 5 THEN
    INSERT INTO public.admin_security_alerts(actor_id, alert_type, details)
    VALUES (
      auth.uid(),
      'high_challenge_volume',
      pg_catalog.jsonb_build_object('report_id', p_need_id, 'window', '1 hour')
    );
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'success', true,
    'message', 'Your community vote has been recorded. This vote cannot be changed.',
    'support_weight', CASE WHEN p_vote_type = 'support' THEN v_weight ELSE 0 END
  );
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'You have already voted on this report. Each account may vote only once.';
END;
$$;
REVOKE ALL ON FUNCTION public.cast_need_vote(uuid, public.vote_type, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cast_need_vote(uuid, public.vote_type, text, boolean) TO authenticated;

-- ---------------------------------------------------------------------------
-- Daily Civic Task progress RPC. All evidence is checked against server-side
-- rows; the client receives progress only and cannot submit points or counts.
-- ---------------------------------------------------------------------------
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
REVOKE ALL ON FUNCTION public.get_my_reward_progress() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_reward_progress() TO authenticated;

-- ---------------------------------------------------------------------------
-- AAL2-only read access to the private reward history, with a view event in the
-- existing administrator audit log.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_fixit_reward_admin_audit(
  p_user_id uuid DEFAULT NULL,
  p_limit integer DEFAULT 100
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_events jsonb;
  v_activity_events jsonb;
  v_task_completions jsonb;
  v_limit integer := GREATEST(1, LEAST(COALESCE(p_limit, 100), 200));
BEGIN
  IF auth.uid() IS NULL
     OR NOT public.is_admin()
     OR COALESCE(auth.jwt()->>'aal', 'aal1') <> 'aal2' THEN
    RAISE EXCEPTION 'Administrator authenticator verification (AAL2) is required.';
  END IF;

  SELECT COALESCE(
    pg_catalog.jsonb_agg(
      pg_catalog.jsonb_build_object(
        'id', h.id,
        'ledger_id', h.ledger_id,
        'user_id', h.user_id,
        'ledger_action', h.ledger_action,
        'event_type', h.event_type,
        'points', h.points,
        'idempotency_key', h.idempotency_key,
        'captured_at', h.captured_at,
        'row_snapshot', h.row_snapshot,
        'previous_snapshot', h.previous_snapshot
      )
      ORDER BY h.captured_at DESC
    ),
    '[]'::jsonb
  )
  INTO v_events
  FROM (
    SELECT *
    FROM private.fixit_reward_history
    WHERE p_user_id IS NULL OR user_id = p_user_id
    ORDER BY captured_at DESC
    LIMIT v_limit
  ) h;

  SELECT COALESCE(
    pg_catalog.jsonb_agg(
      pg_catalog.jsonb_build_object(
        'id', a.id,
        'user_id', a.user_id,
        'activity_type', a.activity_type,
        'activity_ref', a.activity_ref,
        'local_date', a.local_date,
        'occurred_at', a.occurred_at,
        'related_user_id', a.related_user_id,
        'details', a.details
      )
      ORDER BY a.occurred_at DESC
    ),
    '[]'::jsonb
  )
  INTO v_activity_events
  FROM (
    SELECT *
    FROM private.fixit_reward_activity_events
    WHERE p_user_id IS NULL OR user_id = p_user_id
    ORDER BY occurred_at DESC
    LIMIT v_limit
  ) a;

  SELECT COALESCE(
    pg_catalog.jsonb_agg(
      pg_catalog.jsonb_build_object(
        'user_id', c.user_id,
        'local_date', c.local_date,
        'task_key', c.task_key,
        'points_awarded', c.points_awarded,
        'source_ref', c.source_ref,
        'completed_at', c.completed_at
      )
      ORDER BY c.completed_at DESC
    ),
    '[]'::jsonb
  )
  INTO v_task_completions
  FROM (
    SELECT *
    FROM private.fixit_daily_civic_task_completions
    WHERE p_user_id IS NULL OR user_id = p_user_id
    ORDER BY completed_at DESC
    LIMIT v_limit
  ) c;

  INSERT INTO public.fixit_admin_audit_log(actor_id, action, target_key, new_value)
  VALUES (
    auth.uid(),
    'reward_audit_viewed',
    COALESCE(p_user_id::text, 'all'),
    pg_catalog.jsonb_build_object('limit', v_limit)
  );

  RETURN pg_catalog.jsonb_build_object(
    'events', v_events,
    'activity_events', v_activity_events,
    'task_completions', v_task_completions,
    'ledger_event_count', pg_catalog.jsonb_array_length(v_events),
    'activity_event_count', pg_catalog.jsonb_array_length(v_activity_events),
    'task_completion_count', pg_catalog.jsonb_array_length(v_task_completions)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_fixit_reward_admin_audit(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_fixit_reward_admin_audit(uuid, integer) TO authenticated;

-- ---------------------------------------------------------------------------
-- Extend qualifying points without replacing the existing qualification model.
-- Report qualification remains derived from current report status and provenance.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fixit_user_qualifying_points(p_user_id uuid)
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH lots AS (
    SELECT l.report_id,
      CASE
        WHEN COALESCE(l.details->>'origin_event_type', l.event_type) = 'rejected_report_support_reversal'
          THEN 'support_given'
        WHEN COALESCE(l.details->>'origin_event_type', l.event_type) = 'challenge_upheld'
          THEN 'challenge_submitted'
        ELSE COALESCE(l.details->>'origin_event_type', l.event_type)
      END AS origin_event_type,
      COALESCE(NULLIF(l.details->>'origin_user_id', '')::uuid, l.user_id) AS origin_user_id,
      SUM(l.points)::bigint AS amount
    FROM public.community_points_ledger l
    WHERE l.user_id = p_user_id AND l.report_id IS NOT NULL
    GROUP BY l.report_id,
      CASE
        WHEN COALESCE(l.details->>'origin_event_type', l.event_type) = 'rejected_report_support_reversal'
          THEN 'support_given'
        WHEN COALESCE(l.details->>'origin_event_type', l.event_type) = 'challenge_upheld'
          THEN 'challenge_submitted'
        ELSE COALESCE(l.details->>'origin_event_type', l.event_type)
      END,
      COALESCE(NULLIF(l.details->>'origin_user_id', '')::uuid, l.user_id)
  ), report_points AS (
    SELECT GREATEST(COALESCE(SUM(CASE
      WHEN n.status::text IN ('verified', 'verified_qualified') THEN lots.amount
      WHEN n.status::text = 'rejected'
        AND lots.origin_event_type = 'challenge_submitted'
        AND EXISTS (
          SELECT 1 FROM public.need_votes v
          WHERE v.need_id = n.id
            AND v.user_id = lots.origin_user_id
            AND v.vote::text = 'challenge'
        )
      THEN lots.amount
      ELSE 0
    END), 0)::bigint, 0) AS amount
    FROM lots
    JOIN public.needs n ON n.id = lots.report_id
  ), other_qualified AS (
    SELECT COALESCE(SUM(points), 0)::bigint AS amount
    FROM public.community_points_ledger
    WHERE user_id = p_user_id
      AND event_type IN (
        'referral_qualified',
        'referral_revoked',
        'poll_vote',
        'daily_visit',
        'christmas_bonus',
        'main_streak_milestone',
        'power_streak_milestone',
        'daily_civic_task'
      )
  )
  SELECT (SELECT amount FROM report_points) + (SELECT amount FROM other_qualified);
$$;
REVOKE ALL ON FUNCTION public.fixit_user_qualifying_points(uuid) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Backfill current active streak lengths from trusted existing server records.
-- No historical milestone points are paid retroactively. Future milestones
-- are paid when the user reaches the next threshold after this rollout.
-- ---------------------------------------------------------------------------
WITH main_dates AS (
  SELECT DISTINCT
    l.user_id,
    COALESCE(NULLIF(l.details->>'local_date', '')::date,
             (l.created_at AT TIME ZONE 'Africa/Lagos')::date) AS local_date
  FROM public.community_points_ledger l
  WHERE l.event_type = 'daily_visit'
), ranked AS (
  SELECT user_id, local_date,
         local_date - ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY local_date)::integer AS grp
  FROM main_dates
), groups AS (
  SELECT user_id, grp, MIN(local_date) AS cycle_start,
         MAX(local_date) AS last_date, COUNT(*)::integer AS streak_days
  FROM ranked
  GROUP BY user_id, grp
), latest AS (
  SELECT DISTINCT ON (user_id) user_id, cycle_start, last_date, streak_days
  FROM groups
  ORDER BY user_id, last_date DESC
), longest AS (
  SELECT user_id, MAX(streak_days)::integer AS longest_days
  FROM groups
  GROUP BY user_id
)
INSERT INTO private.fixit_user_streaks
  (user_id, streak_type, current_streak, longest_streak, last_activity_date, cycle_started_on)
SELECT latest.user_id, 'main',
       CASE WHEN latest.last_date >= private.fixit_wat_date() - 1 THEN latest.streak_days ELSE 0 END,
       longest.longest_days, latest.last_date, latest.cycle_start
FROM latest
JOIN longest USING (user_id)
ON CONFLICT (user_id, streak_type) DO NOTHING;

WITH power_dates AS (
  SELECT DISTINCT v.user_id,
         (v.created_at AT TIME ZONE 'Africa/Lagos')::date AS local_date
  FROM public.need_votes v
  WHERE NOT EXISTS (
    SELECT 1
    FROM public.community_points_ledger l
    WHERE l.user_id = v.user_id
      AND l.report_id = v.need_id
      AND (
        l.idempotency_key ILIKE '%switch%'
        OR l.idempotency_key ILIKE 'support-given-reversal:%'
        OR l.idempotency_key ILIKE 'challenge-reversal:%'
      )
  )
  UNION
  SELECT DISTINCT b.user_id, (b.created_at AT TIME ZONE 'Africa/Lagos')::date
  FROM public.voting_ballots b
  UNION
  SELECT DISTINCT r.referrer_id, (r.created_at AT TIME ZONE 'Africa/Lagos')::date
  FROM public.fixit_referrals r
  WHERE r.referred_user_id IS NOT NULL
), ranked AS (
  SELECT user_id, local_date,
         local_date - ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY local_date)::integer AS grp
  FROM power_dates
), groups AS (
  SELECT user_id, grp, MIN(local_date) AS cycle_start,
         MAX(local_date) AS last_date, COUNT(*)::integer AS streak_days
  FROM ranked
  GROUP BY user_id, grp
), latest AS (
  SELECT DISTINCT ON (user_id) user_id, cycle_start, last_date, streak_days
  FROM groups
  ORDER BY user_id, last_date DESC
), longest AS (
  SELECT user_id, MAX(streak_days)::integer AS longest_days
  FROM groups
  GROUP BY user_id
)
INSERT INTO private.fixit_user_streaks
  (user_id, streak_type, current_streak, longest_streak, last_activity_date, cycle_started_on)
SELECT latest.user_id, 'power',
       CASE WHEN latest.last_date >= private.fixit_wat_date() - 1 THEN latest.streak_days ELSE 0 END,
       longest.longest_days, latest.last_date, latest.cycle_start
FROM latest
JOIN longest USING (user_id)
ON CONFLICT (user_id, streak_type) DO NOTHING;

NOTIFY pgrst, 'reload schema';
