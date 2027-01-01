DO $migration$
DECLARE
  v_definition text;
  v_old text := 'WHEN ''watch_video_guide'' THEN ''Watch a video guide''';
  v_new text := 'WHEN ''watch_video_guide'' THEN ''Watch video for 30 seconds''';
BEGIN
  SELECT pg_catalog.pg_get_functiondef('public.get_my_reward_progress()'::regprocedure)
    INTO v_definition;

  IF pg_catalog.strpos(v_definition, v_old) > 0 THEN
    EXECUTE pg_catalog.replace(v_definition, v_old, v_new);
  ELSIF pg_catalog.strpos(v_definition, v_new) = 0 THEN
    RAISE EXCEPTION 'Expected video-guide task title was not found.';
  END IF;
END;
$migration$;
