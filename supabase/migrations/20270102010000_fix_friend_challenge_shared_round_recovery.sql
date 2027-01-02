-- FixIt Arena friend challenge shared-clock recovery.
-- Existing arena_friend_submit_answer is deliberately unchanged: when both
-- players answer, it advances the shared round immediately.

CREATE OR REPLACE FUNCTION public.arena_friend_round_state_before_reload_fix(p_session_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  u uuid := auth.uid();
  s public.arena_sessions%rowtype;
  p record;
  idx integer;
  qid uuid;
  presented timestamptz;
  v_inserted integer;
  v_done integer;
  v_settled jsonb;
BEGIN
  IF u IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  -- Same session-row lock used by arena_friend_submit_answer. This serialises
  -- timeout processing, answer submission and concurrent polling.
  SELECT * INTO s
  FROM public.arena_sessions
  WHERE id = p_session_id AND session_type = 'friend'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Match unavailable.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.arena_session_participants
    WHERE session_id = p_session_id AND user_id = u
  ) THEN
    RAISE EXCEPTION 'Not a participant.';
  END IF;

  IF s.status = 'in_progress'
     AND s.shared_round_presented_at IS NULL
     AND s.shared_round_index < s.question_count THEN
    UPDATE public.arena_sessions
    SET shared_round_presented_at = clock_timestamp()
    WHERE id = p_session_id
      AND shared_round_presented_at IS NULL
    RETURNING * INTO s;
  END IF;

  idx := s.shared_round_index;
  presented := s.shared_round_presented_at;

  -- At the shared 50-second deadline, add timeout answers only for players
  -- who have not answered this question. The unique session/user/index key
  -- prevents duplicate timeout rows when multiple clients poll together.
  IF s.status = 'in_progress'
     AND idx < s.question_count
     AND presented IS NOT NULL
     AND clock_timestamp() >= presented + interval '50 seconds' THEN

    FOR p IN
      SELECT sp.user_id
      FROM public.arena_session_participants sp
      WHERE sp.session_id = p_session_id
        AND NOT EXISTS (
          SELECT 1
          FROM public.arena_answers aa
          WHERE aa.session_id = p_session_id
            AND aa.user_id = sp.user_id
            AND aa.question_index = idx
        )
      ORDER BY sp.user_id
    LOOP
      INSERT INTO public.arena_answers(
        session_id, user_id, question_id, question_index,
        answer, is_correct, timed_out, presented_at
      )
      VALUES (
        p_session_id, p.user_id, s.question_ids[idx + 1], idx,
        NULL, false, true, presented
      )
      ON CONFLICT (session_id, user_id, question_index) DO NOTHING;

      GET DIAGNOSTICS v_inserted = ROW_COUNT;
      IF v_inserted = 1 THEN
        UPDATE public.arena_session_participants
        SET answered_count = answered_count + 1,
            current_index = greatest(current_index, idx + 1)
        WHERE session_id = p_session_id
          AND user_id = p.user_id;
      END IF;
    END LOOP;

    SELECT count(*) INTO v_done
    FROM public.arena_answers
    WHERE session_id = p_session_id
      AND question_index = idx;

    IF v_done = 2 THEN
      UPDATE public.arena_sessions
      SET shared_round_index = idx + 1,
          shared_round_presented_at =
            CASE WHEN idx + 1 < question_count
                 THEN clock_timestamp()
                 ELSE NULL
            END
      WHERE id = p_session_id
      RETURNING * INTO s;

      IF idx + 1 = s.question_count THEN
        v_settled := public.arena_settle_friend_match(p_session_id);
        SELECT * INTO s
        FROM public.arena_sessions
        WHERE id = p_session_id;
      END IF;
    END IF;
  END IF;

  idx := least(s.shared_round_index, s.question_count);
  qid := CASE WHEN idx < s.question_count
              THEN s.question_ids[idx + 1]
              ELSE NULL
         END;
  presented := s.shared_round_presented_at;

  RETURN jsonb_build_object(
    'index', idx,
    'question_id', qid,
    'presented_at', presented,
    'remaining_seconds',
      CASE WHEN presented IS NULL THEN 0
           ELSE greatest(
             0,
             ceil(50 - extract(epoch FROM (clock_timestamp() - presented)))::integer
           )
      END,
    'status', s.status,
    'question_count', s.question_count,
    'score', (
      SELECT sp.score
      FROM public.arena_session_participants sp
      WHERE sp.session_id = p_session_id AND sp.user_id = u
    ),
    'opponent_score', (
      SELECT sp.score
      FROM public.arena_session_participants sp
      WHERE sp.session_id = p_session_id AND sp.user_id <> u
      ORDER BY sp.user_id LIMIT 1
    )
  );
END
$function$;


CREATE OR REPLACE FUNCTION public.arena_resume_active_session()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_s public.arena_sessions%rowtype;
  v_p public.arena_session_participants%rowtype;
  v_qid uuid;
  v_elapsed numeric;
  v_remaining integer;
  v_owner boolean;
  v_round jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  SELECT s.* INTO v_s
  FROM public.arena_sessions s
  JOIN public.arena_session_participants p ON p.session_id = s.id
  WHERE p.user_id = v_uid
    AND s.status IN ('waiting', 'in_progress')
    AND coalesce(p.forfeited, false) = false
    AND (
      s.status = 'waiting'
      OR s.session_type = 'friend'
      OR p.current_index < s.question_count
    )
  ORDER BY coalesce(s.started_at, s.created_at) DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  v_owner := (v_s.owner_id = v_uid);

  IF v_s.status = 'waiting' THEN
    SELECT * INTO v_p
    FROM public.arena_session_participants
    WHERE session_id = v_s.id AND user_id = v_uid
    FOR UPDATE;

    RETURN jsonb_build_object(
      'found', true, 'status', 'waiting', 'session_id', v_s.id,
      'session_type', v_s.session_type, 'track', v_s.track,
      'question_count', v_s.question_count, 'question_ids', v_s.question_ids,
      'current_index', v_p.current_index, 'is_owner', v_owner,
      'invite_code', CASE WHEN v_owner THEN v_s.invite_code ELSE NULL END,
      'result_only', false
    );
  END IF;

  IF v_s.session_type = 'friend' THEN
    -- Call the shared-round RPC before locking the participant row. This keeps
    -- lock ordering consistent with answer submission (session, then player).
    v_round := public.arena_friend_round_state(v_s.id);

    SELECT * INTO v_s
    FROM public.arena_sessions
    WHERE id = v_s.id;

    SELECT * INTO v_p
    FROM public.arena_session_participants
    WHERE session_id = v_s.id AND user_id = v_uid;

    IF v_round->>'status' IN ('completed', 'forfeited')
       OR v_round->>'question_id' IS NULL THEN
      RETURN jsonb_build_object(
        'found', true,
        'status', v_round->>'status',
        'session_id', v_s.id,
        'session_type', v_s.session_type,
        'track', v_s.track,
        'question_count', v_s.question_count,
        'question_ids', v_s.question_ids,
        'current_index', coalesce((v_round->>'index')::integer, v_s.shared_round_index),
        'is_owner', v_owner,
        'invite_code', CASE WHEN v_owner THEN v_s.invite_code ELSE NULL END,
        'result_only', true
      );
    END IF;

    RETURN jsonb_build_object(
      'found', true,
      'status', v_round->>'status',
      'session_id', v_s.id,
      'session_type', v_s.session_type,
      'track', v_s.track,
      'question_count', v_s.question_count,
      'question_ids', v_s.question_ids,
      'current_index', (v_round->>'index')::integer,
      'question_id', v_round->>'question_id',
      'remaining_seconds', (v_round->>'remaining_seconds')::integer,
      'is_owner', v_owner,
      'invite_code', CASE WHEN v_owner THEN v_s.invite_code ELSE NULL END,
      'result_only', false
    );
  END IF;

  -- Preserve existing solo-session recovery behaviour.
  SELECT * INTO v_p
  FROM public.arena_session_participants
  WHERE session_id = v_s.id AND user_id = v_uid
  FOR UPDATE;

  v_qid := v_s.question_ids[v_p.current_index + 1];
  IF v_p.question_presented_at IS NOT NULL THEN
    v_elapsed := extract(epoch FROM (clock_timestamp() - v_p.question_presented_at));
    IF v_elapsed >= 50 THEN
      INSERT INTO public.arena_answers(
        session_id, user_id, question_id, question_index,
        answer, is_correct, timed_out, presented_at
      )
      VALUES (
        v_s.id, v_uid, v_qid, v_p.current_index,
        NULL, false, true, v_p.question_presented_at
      )
      ON CONFLICT (session_id, user_id, question_index) DO NOTHING;

      UPDATE public.arena_session_participants
      SET current_index = current_index + 1,
          answered_count = answered_count + 1,
          question_presented_at = NULL,
          last_seen_at = clock_timestamp()
      WHERE session_id = v_s.id
        AND user_id = v_uid
        AND current_index = v_p.current_index;

      v_p.current_index := v_p.current_index + 1;
      v_p.question_presented_at := NULL;

      IF v_p.current_index >= v_s.question_count THEN
        RETURN jsonb_build_object('found', false);
      END IF;
      v_qid := v_s.question_ids[v_p.current_index + 1];
    ELSE
      v_remaining := greatest(1, ceil(50 - v_elapsed)::integer);
    END IF;
  ELSE
    v_remaining := 50;
  END IF;

  RETURN jsonb_build_object(
    'found', true, 'status', v_s.status, 'session_id', v_s.id,
    'session_type', v_s.session_type, 'track', v_s.track,
    'question_count', v_s.question_count, 'question_ids', v_s.question_ids,
    'current_index', v_p.current_index, 'question_id', v_qid,
    'remaining_seconds', coalesce(v_remaining, 50), 'is_owner', v_owner,
    'invite_code', CASE WHEN v_owner THEN v_s.invite_code ELSE NULL END,
    'result_only', false
  );
END
$function$;
