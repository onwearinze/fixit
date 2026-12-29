-- Award one Power Streak activity when all three daily civic tasks
-- have been completed for the same WAT date.
-- Existing reward and streak functions remain unchanged.

CREATE OR REPLACE FUNCTION private.fixit_award_power_streak_for_daily_tasks()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_completed_count integer;
BEGIN
  SELECT count(*)::integer
    INTO v_completed_count
    FROM private.fixit_daily_civic_task_completions c
   WHERE c.user_id = NEW.user_id
     AND c.local_date = NEW.local_date;

  IF v_completed_count = 3 THEN
    PERFORM private.fixit_record_streak_activity(
      NEW.user_id,
      'power',
      'daily_civic_tasks_3_of_3',
      NEW.local_date::text,
      pg_catalog.jsonb_build_object(
        'qualification', 'automatic',
        'reason', 'all_three_daily_civic_tasks_completed',
        'completed_count', 3,
        'local_date', NEW.local_date,
        'timezone', 'Africa/Lagos'
      )
    );
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION
  private.fixit_award_power_streak_for_daily_tasks()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS
  fixit_power_streak_after_three_daily_tasks
  ON private.fixit_daily_civic_task_completions;

CREATE TRIGGER fixit_power_streak_after_three_daily_tasks
AFTER INSERT ON private.fixit_daily_civic_task_completions
FOR EACH ROW
EXECUTE FUNCTION
  private.fixit_award_power_streak_for_daily_tasks();
