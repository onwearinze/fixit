-- FixIt: complete the daily video-guide task after 30 seconds on How it works.
-- The browser counts foreground-visible time; the server enforces a 30-second minimum.
BEGIN;

CREATE TABLE IF NOT EXISTS private.fixit_daily_guide_page_visit_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  local_date date NOT NULL,
  started_at timestamptz NOT NULL DEFAULT now(),
  completed_at timestamptz
);
CREATE INDEX IF NOT EXISTS fixit_daily_guide_page_visit_sessions_user_day_idx
  ON private.fixit_daily_guide_page_visit_sessions(user_id, local_date DESC);
ALTER TABLE private.fixit_daily_guide_page_visit_sessions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.fixit_daily_guide_page_visit_sessions FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.start_daily_civic_guide_page_visit()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_user uuid := auth.uid();
  v_day date := private.fixit_wat_date();
  v_session uuid;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Sign in to complete this daily task.';
  END IF;
  IF NOT ('watch_video_guide' = ANY(private.fixit_get_daily_civic_task_set(v_day))) THEN
    RAISE EXCEPTION 'The video-guide task is not assigned today.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM private.fixit_daily_civic_task_completions c
    WHERE c.user_id=v_user AND c.local_date=v_day AND c.task_key='watch_video_guide'
  ) THEN
    RETURN pg_catalog.jsonb_build_object('completed',true,'already_completed',true);
  END IF;
  INSERT INTO private.fixit_daily_guide_page_visit_sessions(user_id,local_date)
  VALUES(v_user,v_day) RETURNING id INTO v_session;
  RETURN pg_catalog.jsonb_build_object('session_id',v_session,'started',true);
END;
$$;
REVOKE ALL ON FUNCTION public.start_daily_civic_guide_page_visit() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.start_daily_civic_guide_page_visit() TO authenticated;

CREATE OR REPLACE FUNCTION public.complete_daily_civic_guide_page_visit(p_session_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_user uuid := auth.uid();
  v_day date := private.fixit_wat_date();
  v_session private.fixit_daily_guide_page_visit_sessions%ROWTYPE;
  v_points integer := 0;
  v_task_completed boolean := false;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Sign in to complete this daily task.';
  END IF;
  IF p_session_id IS NULL THEN
    RAISE EXCEPTION 'Invalid guide visit session.';
  END IF;

  SELECT * INTO v_session
  FROM private.fixit_daily_guide_page_visit_sessions
  WHERE id=p_session_id AND user_id=v_user AND local_date=v_day
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This guide visit session has expired. Reopen the daily task.';
  END IF;

  IF v_session.completed_at IS NOT NULL THEN
    SELECT c.points_awarded INTO v_points
    FROM private.fixit_daily_civic_task_completions c
    WHERE c.user_id=v_user AND c.local_date=v_day AND c.task_key='watch_video_guide';
    RETURN pg_catalog.jsonb_build_object(
      'completed',true,'points_awarded',COALESCE(v_points,0),'already_completed',true
    );
  END IF;

  IF now()-v_session.started_at < interval '30 seconds' THEN
    RAISE EXCEPTION 'Stay on the How it works page for at least 30 seconds.';
  END IF;
  IF NOT ('watch_video_guide' = ANY(private.fixit_get_daily_civic_task_set(v_day))) THEN
    RAISE EXCEPTION 'The video-guide task is not assigned today.';
  END IF;

  UPDATE private.fixit_daily_guide_page_visit_sessions
  SET completed_at=now()
  WHERE id=p_session_id;

  INSERT INTO private.fixit_daily_task_proofs(user_id,local_date,task_key,proof_ref,details)
  VALUES(
    v_user,v_day,'watch_video_guide',p_session_id::text,
    pg_catalog.jsonb_build_object(
      'method','how_it_works_page_visit',
      'minimum_visible_seconds',30,
      'timezone','Africa/Lagos'
    )
  )
  ON CONFLICT(user_id,local_date,task_key,proof_ref) DO NOTHING;

  v_points := private.fixit_complete_daily_civic_task(v_user,'watch_video_guide',NULL);

  SELECT EXISTS (
    SELECT 1 FROM private.fixit_daily_civic_task_completions c
    WHERE c.user_id=v_user AND c.local_date=v_day AND c.task_key='watch_video_guide'
  ) INTO v_task_completed;

  RETURN pg_catalog.jsonb_build_object(
    'completed',v_task_completed,
    'points_awarded',COALESCE(v_points,0)
  );
END;
$$;
REVOKE ALL ON FUNCTION public.complete_daily_civic_guide_page_visit(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.complete_daily_civic_guide_page_visit(uuid) TO authenticated;

COMMIT;
