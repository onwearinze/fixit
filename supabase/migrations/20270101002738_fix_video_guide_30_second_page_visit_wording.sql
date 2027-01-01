DO $migration$
DECLARE
  v_definition text;
  v_old text := 'Watch at least 80% of one published video guide.';
  v_new text := 'Watch video for 30 seconds. Stay on the How it works page for at least 30 seconds.';
BEGIN
  SELECT pg_catalog.pg_get_functiondef('public.get_my_reward_progress()'::regprocedure)
    INTO v_definition;

  IF pg_catalog.strpos(v_definition, v_old) > 0 THEN
    v_definition := pg_catalog.replace(v_definition, v_old, v_new);
    EXECUTE v_definition;
  ELSIF pg_catalog.strpos(v_definition, v_new) = 0 THEN
    RAISE EXCEPTION 'Expected video-guide wording was not found.';
  END IF;
END;
$migration$;
