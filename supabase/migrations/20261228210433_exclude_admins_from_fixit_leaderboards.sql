-- Exclude administrator accounts from future daily leaderboard snapshots.
-- Existing historical snapshots are intentionally left untouched.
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
      WHERE p.locality_verified IS TRUE AND COALESCE(p.role, 'user') <> 'admin'
        AND u.deleted_at IS NULL AND u.banned_until IS NULL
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

