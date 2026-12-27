-- FixIt Batch 3: make the existing 8 pm WAT reminder streak-aware.
-- The existing cron schedule and delivery reservation key are intentionally retained.

ALTER TABLE public.fixit_daily_reward_reminder_deliveries
  ADD COLUMN IF NOT EXISTS reminder_context jsonb NOT NULL DEFAULT '{}'::jsonb;

COMMENT ON COLUMN public.fixit_daily_reward_reminder_deliveries.reminder_context IS
  'Server-derived WAT-day snapshot of the Main claim and Power Streak requirements included in this reminder.';

CREATE OR REPLACE FUNCTION public.fixit_get_daily_streak_reminder_candidates()
RETURNS TABLE (
  user_id uuid,
  email text,
  display_name text,
  main_claim_pending boolean,
  power_action_pending boolean,
  main_streak_enabled boolean,
  power_streak_enabled boolean,
  main_current_streak integer,
  main_last_activity_date date,
  power_current_streak integer,
  power_last_activity_date date
)
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH today AS (
    SELECT private.fixit_wat_date() AS local_date
  ), flags AS (
    SELECT
      COALESCE(bool_or(enabled) FILTER (WHERE key = 'main_streak_rewards_enabled'), false) AS main_enabled,
      COALESCE(bool_or(enabled) FILTER (WHERE key = 'power_streak_rewards_enabled'), false) AS power_enabled
    FROM public.fixit_feature_flags
    WHERE key IN ('main_streak_rewards_enabled', 'power_streak_rewards_enabled')
  )
  SELECT
    p.id,
    u.email::text,
    COALESCE(p.display_name, '')::text,
    NOT EXISTS (
      SELECT 1
      FROM private.fixit_daily_main_claims claim
      WHERE claim.user_id = p.id AND claim.local_date = today.local_date
    ) AS main_claim_pending,
    flags.power_enabled AND NOT EXISTS (
      SELECT 1
      FROM private.fixit_reward_activity_events activity
      WHERE activity.user_id = p.id
        AND activity.local_date = today.local_date
        AND activity.activity_type IN ('report_vote', 'poll_vote', 'referral_registration')
    ) AS power_action_pending,
    flags.main_enabled,
    flags.power_enabled,
    CASE
      WHEN main_streak.last_activity_date = today.local_date - 1
        THEN COALESCE(main_streak.current_streak, 0)
      ELSE 0
    END::integer,
    main_streak.last_activity_date,
    CASE
      WHEN power_streak.last_activity_date = today.local_date - 1
        THEN COALESCE(power_streak.current_streak, 0)
      ELSE 0
    END::integer,
    power_streak.last_activity_date
  FROM public.profiles p
  JOIN auth.users u ON u.id = p.id
  CROSS JOIN today
  CROSS JOIN flags
  LEFT JOIN private.fixit_user_streaks main_streak
    ON main_streak.user_id = p.id AND main_streak.streak_type = 'main'
  LEFT JOIN private.fixit_user_streaks power_streak
    ON power_streak.user_id = p.id AND power_streak.streak_type = 'power'
  WHERE u.banned_until IS NULL
    AND u.deleted_at IS NULL
    AND (
      NOT EXISTS (
        SELECT 1
        FROM private.fixit_daily_main_claims claim
        WHERE claim.user_id = p.id AND claim.local_date = today.local_date
      )
      OR (
        flags.power_enabled
        AND NOT EXISTS (
          SELECT 1
          FROM private.fixit_reward_activity_events activity
          WHERE activity.user_id = p.id
            AND activity.local_date = today.local_date
            AND activity.activity_type IN ('report_vote', 'poll_vote', 'referral_registration')
        )
      )
    );
$$;

REVOKE ALL ON FUNCTION public.fixit_get_daily_streak_reminder_candidates()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fixit_get_daily_streak_reminder_candidates() TO service_role;

COMMENT ON FUNCTION public.fixit_get_daily_streak_reminder_candidates() IS
  'Service-role-only reminder audience. Returns users with an unclaimed daily five-point Main reward and/or no qualifying Power Streak activity for the current WAT date, with truthful continuation-versus-restart context.';

NOTIFY pgrst, 'reload schema';
