-- FixIt permanent earned badges and approved badge nomenclature.
-- Existing qualifying-points logic remains the sole points eligibility source.
-- Diamond requires 10,000,000 qualifying points plus 30 recorded state-wide #1 days.

CREATE TABLE IF NOT EXISTS public.community_badges_earned (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  badge text NOT NULL CHECK (badge IN (
    'Beginner',
    'Contributor',
    'Community Advocate',
    'Change Maker',
    'Community Champion',
    'Ruby',
    'Diamond'
  )),
  tier smallint NOT NULL CHECK (tier BETWEEN 1 AND 7),
  points_threshold bigint NOT NULL CHECK (points_threshold >= 1),
  qualifying_points_at_award bigint NOT NULL CHECK (qualifying_points_at_award >= points_threshold),
  award_source text NOT NULL CHECK (award_source IN ('qualifying_points', 'state_leaderboard')),
  award_evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  awarded_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT community_badges_earned_user_badge_key UNIQUE (user_id, badge),
  CONSTRAINT community_badges_earned_user_tier_key UNIQUE (user_id, tier)
);

CREATE INDEX IF NOT EXISTS community_badges_earned_user_tier_idx
  ON public.community_badges_earned(user_id, tier DESC);

ALTER TABLE public.community_badges_earned ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "users read own earned badges" ON public.community_badges_earned;
CREATE POLICY "users read own earned badges"
  ON public.community_badges_earned
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

REVOKE ALL ON TABLE public.community_badges_earned FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.community_badges_earned TO authenticated;

-- Private evidence ledger for the 30 daily state-wide first-place appearances
-- required by Diamond. The leaderboard batch will write verified daily winners
-- through the service-role-only function below.
CREATE TABLE IF NOT EXISTS public.community_badge_state_first_place_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  state text NOT NULL CHECK (length(trim(state)) > 0),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  leaderboard_date date NOT NULL,
  snapshot_key text NOT NULL CHECK (length(trim(snapshot_key)) BETWEEN 1 AND 200),
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT community_badge_state_first_place_user_day_key UNIQUE (user_id, leaderboard_date)
);

CREATE UNIQUE INDEX IF NOT EXISTS community_badge_state_first_place_day_uidx
  ON public.community_badge_state_first_place_history (lower(trim(state)), leaderboard_date);
CREATE INDEX IF NOT EXISTS community_badge_state_first_place_user_idx
  ON public.community_badge_state_first_place_history(user_id, leaderboard_date DESC);

ALTER TABLE public.community_badge_state_first_place_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.community_badge_state_first_place_history FROM PUBLIC, anon, authenticated, service_role;

-- Preserve the established badge titles. New Contributor remains the no-badge
-- placeholder; Diamond is awarded separately and is never points-only.
CREATE OR REPLACE FUNCTION public.community_badge_for_points(p_points bigint)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN COALESCE(p_points, 0) >= 10000000 THEN 'Ruby'
    WHEN COALESCE(p_points, 0) >= 1000000 THEN 'Community Champion'
    WHEN COALESCE(p_points, 0) >= 100000 THEN 'Change Maker'
    WHEN COALESCE(p_points, 0) >= 10000 THEN 'Community Advocate'
    WHEN COALESCE(p_points, 0) >= 1000 THEN 'Contributor'
    WHEN COALESCE(p_points, 0) >= 1 THEN 'Beginner'
    ELSE 'New Contributor'
  END;
$$;

CREATE OR REPLACE FUNCTION public.fixit_award_qualifying_badges(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_verified boolean;
  v_points bigint;
  v_first_places bigint;
  v_tier record;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN;
  END IF;

  SELECT p.locality_verified
    INTO v_verified
    FROM public.profiles p
   WHERE p.id = p_user_id;

  IF NOT FOUND OR NOT COALESCE(v_verified, false) THEN
    RETURN;
  END IF;

  -- Do not duplicate or replace the existing qualifying-points source of truth.
  v_points := public.fixit_user_qualifying_points(p_user_id);

  FOR v_tier IN
    SELECT *
      FROM (VALUES
        ('Beginner'::text, 1::smallint, 1::bigint),
        ('Contributor'::text, 2::smallint, 1000::bigint),
        ('Community Advocate'::text, 3::smallint, 10000::bigint),
        ('Change Maker'::text, 4::smallint, 100000::bigint),
        ('Community Champion'::text, 5::smallint, 1000000::bigint),
        ('Ruby'::text, 6::smallint, 10000000::bigint)
      ) AS tiers(badge, tier, threshold)
     WHERE v_points >= threshold
     ORDER BY tier
  LOOP
    INSERT INTO public.community_badges_earned (
      user_id, badge, tier, points_threshold,
      qualifying_points_at_award, award_source, award_evidence
    )
    VALUES (
      p_user_id, v_tier.badge, v_tier.tier, v_tier.threshold,
      v_points, 'qualifying_points',
      jsonb_build_object('qualifying_points_at_award', v_points)
    )
    ON CONFLICT (user_id, badge) DO NOTHING;
  END LOOP;

  SELECT count(*)::bigint
    INTO v_first_places
    FROM public.community_badge_state_first_place_history h
   WHERE h.user_id = p_user_id;

  IF v_points >= 10000000 AND v_first_places >= 30 THEN
    INSERT INTO public.community_badges_earned (
      user_id, badge, tier, points_threshold,
      qualifying_points_at_award, award_source, award_evidence
    )
    VALUES (
      p_user_id, 'Diamond', 7, 10000000,
      v_points, 'state_leaderboard',
      jsonb_build_object(
        'qualifying_points_at_award', v_points,
        'state_wide_first_place_appearances', v_first_places
      )
    )
    ON CONFLICT (user_id, badge) DO NOTHING;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_award_qualifying_badges(uuid) FROM PUBLIC, anon, authenticated, service_role;

-- This function is the existing badge refresh entry point used by the ledger
-- and report-status triggers. It now projects the highest badge ever earned.
CREATE OR REPLACE FUNCTION public.fixit_refresh_qualifying_badge(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_badge text := 'New Contributor';
BEGIN
  IF p_user_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.id = p_user_id
  ) THEN
    RETURN;
  END IF;

  PERFORM public.fixit_award_qualifying_badges(p_user_id);

  SELECT e.badge
    INTO v_badge
    FROM public.community_badges_earned e
   WHERE e.user_id = p_user_id
   ORDER BY e.tier DESC
   LIMIT 1;

  INSERT INTO public.community_badge_public(user_id, badge, updated_at)
  VALUES (p_user_id, COALESCE(v_badge, 'New Contributor'), now())
  ON CONFLICT (user_id)
  DO UPDATE SET
    badge = EXCLUDED.badge,
    updated_at = EXCLUDED.updated_at;
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_refresh_qualifying_badge(uuid) FROM PUBLIC, anon, authenticated, service_role;

-- Remove the legacy raw-ledger-sum trigger. The existing qualifying-points
-- ledger trigger remains responsible for refreshing badges.
DROP TRIGGER IF EXISTS community_points_sync_public_badge ON public.community_points_ledger;

-- Profile creation still seeds the public projection, now through the
-- permanent earned-badge pathway rather than raw ledger totals.
CREATE OR REPLACE FUNCTION public.seed_community_badge_public()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fixit_refresh_qualifying_badge(NEW.id);
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.seed_community_badge_public() FROM PUBLIC, anon, authenticated, service_role;

-- If a member completes locality verification after earning qualifying points,
-- evaluate their existing qualifying total immediately. Previously earned
-- badges are never deleted when verification status later changes.
CREATE OR REPLACE FUNCTION public.fixit_refresh_badge_after_profile_verification()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.locality_verified IS DISTINCT FROM NEW.locality_verified THEN
    PERFORM public.fixit_refresh_qualifying_badge(NEW.id);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_refresh_badge_after_profile_verification() FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS fixit_profile_badge_verification_sync ON public.profiles;
CREATE TRIGGER fixit_profile_badge_verification_sync
AFTER UPDATE OF locality_verified ON public.profiles
FOR EACH ROW
EXECUTE FUNCTION public.fixit_refresh_badge_after_profile_verification();

-- Trusted leaderboard refreshes call this once for each verified state-wide
-- #1 result. The unique state/date index makes the record idempotent and
-- prevents a second winner being recorded for the same state and day.
CREATE OR REPLACE FUNCTION public.fixit_record_state_leaderboard_first_place(
  p_state text,
  p_user_id uuid,
  p_leaderboard_date date,
  p_snapshot_key text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_inserted integer;
BEGIN
  IF p_state IS NULL OR length(trim(p_state)) = 0
     OR p_user_id IS NULL
     OR p_leaderboard_date IS NULL
     OR p_snapshot_key IS NULL
     OR length(trim(p_snapshot_key)) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'A valid state, user, leaderboard date and snapshot key are required.';
  END IF;

  IF p_leaderboard_date > (now() AT TIME ZONE 'Africa/Lagos')::date THEN
    RAISE EXCEPTION 'A future leaderboard date cannot be recorded.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.id = p_user_id
  ) THEN
    RAISE EXCEPTION 'The leaderboard user does not exist.';
  END IF;

  INSERT INTO public.community_badge_state_first_place_history (
    state, user_id, leaderboard_date, snapshot_key
  )
  VALUES (trim(p_state), p_user_id, p_leaderboard_date, trim(p_snapshot_key))
  ON CONFLICT DO NOTHING;

  GET DIAGNOSTICS v_inserted = ROW_COUNT;

  IF v_inserted = 1 THEN
    PERFORM public.fixit_refresh_qualifying_badge(p_user_id);
  END IF;

  RETURN v_inserted = 1;
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_record_state_leaderboard_first_place(text, uuid, date, text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.fixit_record_state_leaderboard_first_place(text, uuid, date, text) TO service_role;

-- Keep the existing get_my_reward_summary response contract while returning
-- the permanent highest-earned badge rather than a recalculated transient tier.
CREATE OR REPLACE FUNCTION public.get_my_reward_summary()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = 'public'
AS $function$
DECLARE
  v_earned bigint;
  v_qualifying bigint;
  v_transfers bigint;
  v_balance bigint;
  v_pubid text;
  v_recent jsonb;
  v_verified boolean;
  v_badge text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in to view your rewards.';
  END IF;

  SELECT locality_verified INTO v_verified
  FROM public.profiles WHERE id = auth.uid();

  SELECT
    COALESCE(sum(points) FILTER (WHERE event_type NOT IN ('points_transfer_in','points_transfer_out')),0)::bigint,
    COALESCE(sum(points) FILTER (WHERE event_type='points_transfer_in'),0)::bigint,
    COALESCE(sum(points),0)::bigint
  INTO v_earned, v_transfers, v_balance
  FROM public.community_points_ledger
  WHERE user_id = auth.uid();

  v_qualifying := public.fixit_user_qualifying_points(auth.uid());

  SELECT public_id INTO v_pubid
  FROM public.profiles WHERE id = auth.uid();

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', id, 'points', points, 'event_type', event_type,
        'created_at', created_at, 'details', details
      ) ORDER BY created_at DESC
    ), '[]'::jsonb
  )
  INTO v_recent
  FROM (
    SELECT * FROM public.community_points_ledger
    WHERE user_id = auth.uid()
    ORDER BY created_at DESC
    LIMIT 12
  ) x;

  SELECT badge INTO v_badge
  FROM public.community_badge_public
  WHERE user_id = auth.uid();

  RETURN jsonb_build_object(
    'earned_points', v_earned,
    'qualifying_points', v_qualifying,
    'unlocked_qualifying_points', CASE WHEN COALESCE(v_verified,false) THEN v_qualifying ELSE 0 END,
    'locked_qualifying_points', CASE WHEN COALESCE(v_verified,false) THEN 0 ELSE v_qualifying END,
    'locality_verified', COALESCE(v_verified,false),
    'token_conversion_eligible', COALESCE(v_verified,false),
    'transferred_points', v_transfers,
    'points_balance', v_balance,
    'badge', COALESCE(v_badge, 'New Contributor'),
    'public_id', v_pubid,
    'recent', v_recent
  );
END;
$function$;

-- Backfill all currently supportable tiers from the existing qualifying-points
-- calculation. This cannot reconstruct badges previously lost before a
-- permanent history existed; it records every tier supported at deployment.
DO $$
DECLARE
  v_user record;
BEGIN
  FOR v_user IN SELECT id FROM public.profiles LOOP
    PERFORM public.fixit_refresh_qualifying_badge(v_user.id);
  END LOOP;
END;
$$;


-- Keep the legacy points-summary RPC aligned with the permanent public badge
-- projection while preserving its existing response shape and raw total_points.
CREATE OR REPLACE FUNCTION public.get_my_community_points()
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = 'public'
AS $$
  SELECT jsonb_build_object(
    'total_points', COALESCE(sum(l.points), 0),
    'badge', COALESCE((
      SELECT b.badge
      FROM public.community_badge_public b
      WHERE b.user_id = auth.uid()
    ), 'New Contributor'),
    'recent', COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'points', l.points,
          'event_type', l.event_type,
          'created_at', l.created_at,
          'details', l.details
        ) ORDER BY l.created_at DESC
      ) FILTER (WHERE l.id IS NOT NULL),
      '[]'::jsonb
    )
  )
  FROM public.community_points_ledger l
  WHERE l.user_id = auth.uid();
$$;

NOTIFY pgrst, 'reload schema';
