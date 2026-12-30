-- FixIt: initialise Power Streaks when a qualifying activity is recorded
-- and repair today's already-qualified daily-task completions.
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
SET search_path TO ''
AS $function$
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

  IF v_streak.last_activity_date IS NULL THEN
    v_next := 1;
    v_cycle_start := v_day;
  ELSIF v_streak.last_activity_date = v_day THEN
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
$function$;

-- Repair today's users whose qualifying task event was recorded while their
-- pre-created Power Streak row still had a NULL last_activity_date.
UPDATE private.fixit_user_streaks s
SET current_streak = 1,
    longest_streak = GREATEST(s.longest_streak, 1),
    last_activity_date = e.local_date,
    cycle_started_on = COALESCE(s.cycle_started_on, e.local_date),
    updated_at = pg_catalog.now()
FROM private.fixit_reward_activity_events e
WHERE e.user_id = s.user_id
  AND s.streak_type = 'power'
  AND e.activity_type = 'daily_civic_tasks_3_of_3'
  AND e.local_date = private.fixit_wat_date()
  AND s.last_activity_date IS NULL;
