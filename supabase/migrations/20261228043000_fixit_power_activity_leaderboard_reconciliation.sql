-- Repair Power activity recording, reconcile historical source activity, and make
-- daily leaderboard snapshots safely rebuildable.
-- This migration mirrors the production repair applied on 2026-12-28.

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
  PERFORM private.fixit_complete_daily_civic_task(
    NEW.user_id, 'support_or_challenge_report', NEW.need_id
  );
  RETURN NEW;
END;
$$;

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
  -- Poll voting is a Power activity, not the separate share_poll civic task.
  RETURN NEW;
END;
$$;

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
    PERFORM private.fixit_complete_daily_civic_task(
      NEW.referrer_id, 'referral_registration', NULL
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

-- Backfill historical report votes, poll ballots, and non-revoked referral
-- registrations using each source row's original WAT calendar date.
INSERT INTO private.fixit_reward_activity_events
  (user_id, activity_type, activity_ref, local_date, occurred_at, details)
SELECT nv.user_id, 'report_vote', nv.need_id::text,
       (nv.created_at AT TIME ZONE 'Africa/Lagos')::date, nv.created_at,
       pg_catalog.jsonb_build_object('need_id', nv.need_id, 'vote', nv.vote::text, 'backfilled', true)
FROM public.need_votes nv
WHERE nv.user_id IS NOT NULL AND nv.need_id IS NOT NULL
ON CONFLICT (user_id, activity_type, activity_ref, local_date) DO NOTHING;

INSERT INTO private.fixit_reward_activity_events
  (user_id, activity_type, activity_ref, local_date, occurred_at, details)
SELECT vb.user_id, 'poll_vote', vb.poll_id::text,
       (vb.created_at AT TIME ZONE 'Africa/Lagos')::date, vb.created_at,
       pg_catalog.jsonb_build_object('poll_id', vb.poll_id, 'candidate_id', vb.candidate_id, 'backfilled', true)
FROM public.voting_ballots vb
WHERE vb.user_id IS NOT NULL AND vb.poll_id IS NOT NULL
ON CONFLICT (user_id, activity_type, activity_ref, local_date) DO NOTHING;

INSERT INTO private.fixit_reward_activity_events
  (user_id, activity_type, activity_ref, local_date, occurred_at, related_user_id, details)
SELECT fr.referrer_id, 'referral_registration', fr.id::text,
       (fr.created_at AT TIME ZONE 'Africa/Lagos')::date, fr.created_at, fr.referred_user_id,
       pg_catalog.jsonb_build_object('referral_id', fr.id, 'referred_user_id', fr.referred_user_id, 'backfilled', true)
FROM public.fixit_referrals fr
WHERE fr.referrer_id IS NOT NULL
  AND fr.referred_user_id IS NOT NULL
  AND fr.status IS DISTINCT FROM 'revoked'
ON CONFLICT (user_id, activity_type, activity_ref, local_date) DO NOTHING;

-- Reconcile Power streak state from the complete deduplicated Power activity
-- history. Existing longest streaks are never reduced; no milestone points are
-- awarded retroactively by this reconciliation.
WITH activity_days AS (
  SELECT DISTINCT e.user_id, e.local_date
  FROM private.fixit_reward_activity_events e
  WHERE e.activity_type IN ('report_vote', 'poll_vote', 'referral_registration')
), numbered AS (
  SELECT user_id, local_date,
         local_date - (row_number() OVER (PARTITION BY user_id ORDER BY local_date))::integer AS island
  FROM activity_days
), runs AS (
  SELECT user_id, min(local_date) AS run_start, max(local_date) AS run_end,
         count(*)::integer AS run_length
  FROM numbered
  GROUP BY user_id, island
), best AS (
  SELECT user_id, max(run_length)::integer AS longest_streak
  FROM runs GROUP BY user_id
), latest AS (
  SELECT DISTINCT ON (user_id) user_id, run_start, run_end, run_length
  FROM runs ORDER BY user_id, run_end DESC
)
INSERT INTO private.fixit_user_streaks
  (user_id, streak_type, current_streak, longest_streak, last_activity_date, cycle_started_on, updated_at)
SELECT l.user_id, 'power',
       CASE WHEN l.run_end >= private.fixit_wat_date() - 1 THEN l.run_length ELSE 0 END,
       b.longest_streak, l.run_end,
       CASE WHEN l.run_end >= private.fixit_wat_date() - 1 THEN l.run_start ELSE l.run_end END,
       pg_catalog.now()
FROM latest l
JOIN best b ON b.user_id = l.user_id
ON CONFLICT (user_id, streak_type) DO UPDATE
SET current_streak = EXCLUDED.current_streak,
    longest_streak = GREATEST(private.fixit_user_streaks.longest_streak, EXCLUDED.longest_streak),
    last_activity_date = EXCLUDED.last_activity_date,
    cycle_started_on = EXCLUDED.cycle_started_on,
    updated_at = pg_catalog.now();

CREATE OR REPLACE FUNCTION private.fixit_build_daily_leaderboard_snapshots(p_leaderboard_date date)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_snapshot_id uuid;
  v_snapshot_key text;
  v_scope record;
  v_created integer := 0;
  v_first_place record;
BEGIN
  IF p_leaderboard_date IS NULL OR p_leaderboard_date > (now() AT TIME ZONE 'Africa/Lagos')::date THEN
    RAISE EXCEPTION 'A valid non-future WAT leaderboard date is required.';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('fixit-leaderboard:' || p_leaderboard_date::text, 0));

  FOR v_scope IN
    SELECT 'national'::text AS scope, 'Nigeria'::text AS scope_key
    UNION ALL
    SELECT DISTINCT 'state'::text, trim(p.state)
    FROM public.profiles p
    WHERE p.locality_verified IS TRUE AND NULLIF(trim(p.state), '') IS NOT NULL
  LOOP
    v_snapshot_key := 'fixit:' || v_scope.scope || ':' || lower(v_scope.scope_key) || ':' || p_leaderboard_date::text;
    SELECT id INTO v_snapshot_id FROM private.fixit_leaderboard_snapshots
    WHERE leaderboard_date = p_leaderboard_date AND scope = v_scope.scope
      AND lower(scope_key) = lower(v_scope.scope_key) FOR UPDATE;

    IF v_snapshot_id IS NOT NULL THEN
      DELETE FROM private.fixit_leaderboard_snapshots WHERE id = v_snapshot_id;
      v_snapshot_id := NULL;
    END IF;

    INSERT INTO private.fixit_leaderboard_snapshots(leaderboard_date, scope, scope_key, snapshot_key)
    VALUES (p_leaderboard_date, v_scope.scope, v_scope.scope_key, v_snapshot_key)
    RETURNING id INTO v_snapshot_id;

    WITH eligible AS (
      SELECT p.id AS user_id, p.public_id,
        public.fixit_user_qualifying_points(p.id) AS qualifying_points,
        COALESCE(main.longest_streak, 0)::integer AS best_main_streak,
        COALESCE(power.longest_streak, 0)::integer AS best_power_streak,
        COALESCE(activity.power_activity_days, 0)::bigint AS power_activity_days
      FROM public.profiles p
      LEFT JOIN private.fixit_user_streaks main ON main.user_id = p.id AND main.streak_type = 'main'
      LEFT JOIN private.fixit_user_streaks power ON power.user_id = p.id AND power.streak_type = 'power'
      LEFT JOIN LATERAL (
        SELECT count(DISTINCT e.local_date)::bigint AS power_activity_days
        FROM private.fixit_reward_activity_events e
        WHERE e.user_id = p.id
          AND e.activity_type IN ('report_vote', 'poll_vote', 'referral_registration')
      ) activity ON true
      JOIN auth.users u ON u.id = p.id
      WHERE p.locality_verified IS TRUE AND u.deleted_at IS NULL AND u.banned_until IS NULL
        AND (v_scope.scope = 'national' OR lower(trim(p.state)) = lower(trim(v_scope.scope_key)))
    ), metric_ranks AS (
      SELECT *,
        rank() OVER (ORDER BY qualifying_points DESC) AS points_position,
        rank() OVER (ORDER BY best_main_streak DESC) AS main_streak_position,
        rank() OVER (ORDER BY best_power_streak DESC) AS power_streak_position,
        rank() OVER (ORDER BY power_activity_days DESC) AS power_days_position
      FROM eligible
    ), scored AS (
      SELECT *, (points_position + main_streak_position + power_streak_position + power_days_position)::bigint AS combined_score
      FROM metric_ranks
    ), attained AS (
      SELECT s.*, COALESCE((
        SELECT min(old.first_attained_at)
        FROM private.fixit_leaderboard_snapshots os
        JOIN private.fixit_leaderboard_snapshot_rows old ON old.snapshot_id = os.id
        WHERE os.scope = v_scope.scope AND lower(os.scope_key) = lower(v_scope.scope_key)
          AND old.user_id = s.user_id AND old.combined_score = s.combined_score
          AND old.qualifying_points = s.qualifying_points
      ), now()) AS first_attained_at
      FROM scored s
    ), final_rows AS (
      SELECT *, row_number() OVER (
        ORDER BY combined_score, qualifying_points DESC, first_attained_at, public_id
      ) AS overall_position
      FROM attained
    )
    INSERT INTO private.fixit_leaderboard_snapshot_rows(
      snapshot_id, user_id, qualifying_points, best_main_streak, best_power_streak, power_activity_days,
      points_position, main_streak_position, power_streak_position, power_days_position,
      combined_score, overall_position, first_attained_at
    )
    SELECT v_snapshot_id, user_id, qualifying_points, best_main_streak, best_power_streak, power_activity_days,
      points_position, main_streak_position, power_streak_position, power_days_position,
      combined_score, overall_position, first_attained_at
    FROM final_rows;

    v_created := v_created + 1;
    IF v_scope.scope = 'state' THEN
      SELECT user_id INTO v_first_place
      FROM private.fixit_leaderboard_snapshot_rows
      WHERE snapshot_id = v_snapshot_id AND overall_position = 1;
      IF FOUND THEN
        PERFORM public.fixit_record_state_leaderboard_first_place(
          v_scope.scope_key, v_first_place.user_id, p_leaderboard_date, v_snapshot_key
        );
      END IF;
    END IF;
    v_snapshot_id := NULL;
  END LOOP;
  RETURN jsonb_build_object('leaderboard_date', p_leaderboard_date, 'snapshots_created', v_created, 'replaced_existing', true);
END;
$$;

REVOKE ALL ON FUNCTION private.fixit_build_daily_leaderboard_snapshots(date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.fixit_build_daily_leaderboard_snapshots(date) TO service_role;
