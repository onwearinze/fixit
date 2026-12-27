-- FixIt Batch 4: trusted national and state leaderboard snapshots.
-- Four equally weighted component ranks; lower combined rank is better.

CREATE TABLE IF NOT EXISTS private.fixit_leaderboard_snapshots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  leaderboard_date date NOT NULL,
  scope text NOT NULL CHECK (scope IN ('national','state')),
  scope_key text NOT NULL,
  snapshot_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fixit_leaderboard_snapshot_scope_day_key UNIQUE (leaderboard_date, scope, scope_key)
);

CREATE TABLE IF NOT EXISTS private.fixit_leaderboard_snapshot_rows (
  snapshot_id uuid NOT NULL REFERENCES private.fixit_leaderboard_snapshots(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  qualifying_points bigint NOT NULL DEFAULT 0 CHECK (qualifying_points >= 0),
  best_main_streak integer NOT NULL DEFAULT 0 CHECK (best_main_streak >= 0),
  best_power_streak integer NOT NULL DEFAULT 0 CHECK (best_power_streak >= 0),
  power_activity_days bigint NOT NULL DEFAULT 0 CHECK (power_activity_days >= 0),
  points_position bigint NOT NULL,
  main_streak_position bigint NOT NULL,
  power_streak_position bigint NOT NULL,
  power_days_position bigint NOT NULL,
  combined_score bigint NOT NULL,
  overall_position bigint NOT NULL,
  first_attained_at timestamptz NOT NULL,
  PRIMARY KEY (snapshot_id, user_id),
  UNIQUE (snapshot_id, overall_position)
);
CREATE INDEX IF NOT EXISTS fixit_leaderboard_rows_user_idx
  ON private.fixit_leaderboard_snapshot_rows(user_id, snapshot_id);

REVOKE ALL ON TABLE private.fixit_leaderboard_snapshots FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE private.fixit_leaderboard_snapshot_rows FROM PUBLIC, anon, authenticated, service_role;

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
    INSERT INTO private.fixit_leaderboard_snapshots(leaderboard_date, scope, scope_key, snapshot_key)
    VALUES (p_leaderboard_date, v_scope.scope, v_scope.scope_key, v_snapshot_key)
    ON CONFLICT (leaderboard_date, scope, scope_key) DO NOTHING
    RETURNING id INTO v_snapshot_id;

    IF v_snapshot_id IS NULL THEN
      CONTINUE;
    END IF;

    WITH eligible AS (
      SELECT
        p.id AS user_id,
        p.public_id,
        public.fixit_user_qualifying_points(p.id) AS qualifying_points,
        COALESCE(main.longest_streak, 0)::integer AS best_main_streak,
        COALESCE(power.longest_streak, 0)::integer AS best_power_streak,
        COALESCE(activity.power_activity_days, 0)::bigint AS power_activity_days
      FROM public.profiles p
      LEFT JOIN private.fixit_user_streaks main
        ON main.user_id = p.id AND main.streak_type = 'main'
      LEFT JOIN private.fixit_user_streaks power
        ON power.user_id = p.id AND power.streak_type = 'power'
      LEFT JOIN LATERAL (
        SELECT count(DISTINCT e.local_date)::bigint AS power_activity_days
        FROM private.fixit_reward_activity_events e
        WHERE e.user_id = p.id
          AND e.activity_type IN ('report_vote','poll_vote','referral_registration')
      ) activity ON true
      JOIN auth.users u ON u.id = p.id
      WHERE p.locality_verified IS TRUE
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
      SELECT s.*,
        COALESCE((
          SELECT min(old.first_attained_at)
          FROM private.fixit_leaderboard_snapshots old_snapshot
          JOIN private.fixit_leaderboard_snapshot_rows old
            ON old.snapshot_id = old_snapshot.id
          WHERE old_snapshot.scope = v_scope.scope
            AND lower(old_snapshot.scope_key) = lower(v_scope.scope_key)
            AND old.user_id = s.user_id
            AND old.combined_score = s.combined_score
            AND old.qualifying_points = s.qualifying_points
        ), now()) AS first_attained_at
      FROM scored s
    ), final_rows AS (
      SELECT *, row_number() OVER (
        ORDER BY combined_score ASC, qualifying_points DESC, first_attained_at ASC, public_id ASC
      ) AS overall_position
      FROM attained
    )
    INSERT INTO private.fixit_leaderboard_snapshot_rows (
      snapshot_id,user_id,qualifying_points,best_main_streak,best_power_streak,power_activity_days,
      points_position,main_streak_position,power_streak_position,power_days_position,
      combined_score,overall_position,first_attained_at
    )
    SELECT v_snapshot_id,user_id,qualifying_points,best_main_streak,best_power_streak,power_activity_days,
      points_position,main_streak_position,power_streak_position,power_days_position,
      combined_score,overall_position,first_attained_at
    FROM final_rows;

    v_created := v_created + 1;

    IF v_scope.scope = 'state' THEN
      SELECT r.user_id INTO v_first_place
      FROM private.fixit_leaderboard_snapshot_rows r
      WHERE r.snapshot_id = v_snapshot_id AND r.overall_position = 1;
      IF FOUND THEN
        PERFORM public.fixit_record_state_leaderboard_first_place(
          v_scope.scope_key, v_first_place.user_id, p_leaderboard_date, v_snapshot_key
        );
      END IF;
    END IF;
    v_snapshot_id := NULL;
  END LOOP;

  RETURN jsonb_build_object('leaderboard_date',p_leaderboard_date,'snapshots_created',v_created);
END;
$$;
REVOKE ALL ON FUNCTION private.fixit_build_daily_leaderboard_snapshots(date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.fixit_build_daily_leaderboard_snapshots(date) TO service_role;

CREATE OR REPLACE FUNCTION public.get_fixit_leaderboard(p_scope text, p_state text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_state text;
  v_scope_key text;
  v_snapshot_id uuid;
  v_date date;
  v_top jsonb;
  v_mine jsonb;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Sign in to view the leaderboard.'; END IF;
  IF p_scope NOT IN ('national','state') THEN RAISE EXCEPTION 'Unsupported leaderboard scope.'; END IF;

  SELECT trim(p.state) INTO v_state
  FROM public.profiles p
  WHERE p.id = v_user_id AND p.locality_verified IS TRUE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Verify your locality to participate in the leaderboard.'; END IF;

  IF p_scope = 'national' THEN
    v_scope_key := 'Nigeria';
  ELSE
    v_scope_key := COALESCE(NULLIF(trim(p_state),''),v_state);
    IF lower(v_scope_key) <> lower(v_state) THEN
      RAISE EXCEPTION 'The state leaderboard is limited to your verified state.';
    END IF;
  END IF;

  SELECT s.id,s.leaderboard_date INTO v_snapshot_id,v_date
  FROM private.fixit_leaderboard_snapshots s
  WHERE s.scope = p_scope AND lower(s.scope_key) = lower(v_scope_key)
  ORDER BY s.leaderboard_date DESC LIMIT 1;
  IF v_snapshot_id IS NULL THEN
    RETURN jsonb_build_object('scope',p_scope,'scope_key',v_scope_key,'leaderboard_date',NULL,'top', '[]'::jsonb,'me',NULL);
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'position',r.overall_position,
    'label',CASE WHEN r.user_id = v_user_id THEN COALESCE(p.display_name,'You')
      ELSE CASE WHEN length(COALESCE(p.public_id,'')) > 4 THEN left(p.public_id,2) || '••••' || right(p.public_id,2) ELSE '••••' END END,
    'is_me',r.user_id = v_user_id,
    'qualifying_points',r.qualifying_points,
    'best_main_streak',r.best_main_streak,
    'best_power_streak',r.best_power_streak,
    'power_activity_days',r.power_activity_days,
    'combined_score',r.combined_score
  ) ORDER BY r.overall_position),'[]'::jsonb)
  INTO v_top
  FROM private.fixit_leaderboard_snapshot_rows r
  JOIN public.profiles p ON p.id = r.user_id
  WHERE r.snapshot_id = v_snapshot_id AND r.overall_position <= 100;

  SELECT jsonb_build_object(
    'position',r.overall_position,
    'label',COALESCE(p.display_name,'You'),
    'is_me',true,
    'qualifying_points',r.qualifying_points,
    'best_main_streak',r.best_main_streak,
    'best_power_streak',r.best_power_streak,
    'power_activity_days',r.power_activity_days,
    'combined_score',r.combined_score
  ) INTO v_mine
  FROM private.fixit_leaderboard_snapshot_rows r
  JOIN public.profiles p ON p.id = r.user_id
  WHERE r.snapshot_id = v_snapshot_id AND r.user_id = v_user_id;

  RETURN jsonb_build_object('scope',p_scope,'scope_key',v_scope_key,'leaderboard_date',v_date,'top',v_top,'me',v_mine);
END;
$$;
REVOKE ALL ON FUNCTION public.get_fixit_leaderboard(text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_fixit_leaderboard(text,text) TO authenticated;

-- Daily snapshot at 00:10 WAT, capturing the completed previous WAT date.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'fixit-daily-leaderboard-snapshot') THEN
      PERFORM cron.schedule(
        'fixit-daily-leaderboard-snapshot',
        '10 23 * * *',
        $job$SELECT private.fixit_build_daily_leaderboard_snapshots((now() AT TIME ZONE 'Africa/Lagos')::date - 1);$job$
      );
    END IF;
  END IF;
END;
$$;

COMMENT ON TABLE private.fixit_leaderboard_snapshots IS 'Immutable daily WAT snapshots for national and state FixIt leaderboards.';
COMMENT ON TABLE private.fixit_leaderboard_snapshot_rows IS 'Server-calculated component ranks, equal-weight composite score and final position for each snapshot.';
COMMENT ON FUNCTION public.get_fixit_leaderboard(text,text) IS 'Returns the latest national or caller verified-state leaderboard: public IDs masked for other members and caller full name visible only to self.';
