-- Automatically record missed FixIt Arena daily attempts after 9 PM WAT.

CREATE OR REPLACE FUNCTION public.arena_record_daily_misses()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_day date;
  v_inserted integer := 0;
BEGIN
  IF (clock_timestamp() AT TIME ZONE 'Africa/Lagos')::time < time '21:00' THEN
    RETURN 0;
  END IF;

  v_day := (clock_timestamp() AT TIME ZONE 'Africa/Lagos')::date;

  INSERT INTO public.arena_daily_attempts (
    user_id, day_key, track, status, score, missed_at
  )
  SELECT
    m.user_id, v_day, m.track, 'missed', 0, clock_timestamp()
  FROM public.arena_members m
  JOIN public.profiles p ON p.id = m.user_id
  WHERE m.is_active = true
    AND p.locality_verified = true
    AND NOT EXISTS (
      SELECT 1
      FROM public.arena_daily_attempts a
      WHERE a.user_id = m.user_id
        AND a.day_key = v_day
    )
  ON CONFLICT (user_id, day_key) DO NOTHING;

  GET DIAGNOSTICS v_inserted = ROW_COUNT;
  RETURN v_inserted;
END;
$$;

REVOKE ALL ON FUNCTION public.arena_record_daily_misses()
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.arena_record_daily_misses()
  TO service_role;

DO $$
DECLARE
  v_job record;
BEGIN
  FOR v_job IN
    SELECT jobid FROM cron.job
    WHERE jobname = 'fixit-arena-record-daily-misses'
  LOOP
    PERFORM cron.unschedule(v_job.jobid);
  END LOOP;

  PERFORM cron.schedule(
    'fixit-arena-record-daily-misses',
    '* * * * *',
    'SELECT public.arena_record_daily_misses();'
  );
END;
$$;
