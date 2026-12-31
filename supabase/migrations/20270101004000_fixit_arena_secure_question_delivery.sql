-- FixIt Arena Batch 5
-- Secure question delivery and friend-session polling.
-- Correct answers are returned only after the caller has submitted an answer.

CREATE OR REPLACE FUNCTION public.arena_get_question_for_session(
  p_session_id uuid,
  p_question_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_session public.arena_sessions%rowtype;
  v_index integer;
  v_question public.arena_questions%rowtype;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  SELECT s.*
    INTO v_session
    FROM public.arena_sessions s
    JOIN public.arena_session_participants p
      ON p.session_id = s.id
   WHERE s.id = p_session_id
     AND p.user_id = v_uid
     AND NOT p.forfeited
     AND s.status = 'in_progress';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'This Arena session is not active for your account.';
  END IF;

  IF v_session.session_type = 'friend' THEN
    v_index := v_session.shared_round_index;
  ELSE
    SELECT p.current_index
      INTO v_index
      FROM public.arena_session_participants p
     WHERE p.session_id = p_session_id
       AND p.user_id = v_uid
       AND NOT p.forfeited;
  END IF;

  IF v_index IS NULL
     OR v_index < 0
     OR v_index >= v_session.question_count
     OR v_session.question_ids[v_index + 1] IS DISTINCT FROM p_question_id
  THEN
    RAISE EXCEPTION 'Question sequence mismatch.';
  END IF;

  SELECT q.*
    INTO v_question
    FROM public.arena_questions q
   WHERE q.id = p_question_id
     AND q.is_active;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Question unavailable.';
  END IF;

  -- Never return correct_option or any answer-key field here.
  RETURN jsonb_build_object(
    'id', v_question.id,
    'category', v_question.category,
    'subcategory', v_question.subcategory,
    'question_text', v_question.question_text,
    'options', v_question.options,
    'difficulty', v_question.difficulty
  );
END;
$$;

REVOKE ALL ON FUNCTION public.arena_get_question_for_session(uuid, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.arena_get_question_for_session(uuid, uuid)
  TO authenticated;


CREATE OR REPLACE FUNCTION public.arena_friend_session_state(
  p_session_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_session public.arena_sessions%rowtype;
  v_index integer;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  SELECT s.*
    INTO v_session
    FROM public.arena_sessions s
    JOIN public.arena_session_participants p
      ON p.session_id = s.id
   WHERE s.id = p_session_id
     AND s.session_type = 'friend'
     AND p.user_id = v_uid
     AND NOT p.forfeited;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'You are not an active participant in this challenge.';
  END IF;

  SELECT p.current_index
    INTO v_index
    FROM public.arena_session_participants p
   WHERE p.session_id = p_session_id
     AND p.user_id = v_uid;

  RETURN jsonb_build_object(
    'status', v_session.status,
    'question_ids',
      CASE WHEN v_session.status = 'in_progress'
           THEN to_jsonb(v_session.question_ids)
           ELSE '[]'::jsonb END,
    'track', v_session.track,
    'question_count', v_session.question_count,
    'current_index', coalesce(v_index, 0)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.arena_friend_session_state(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.arena_friend_session_state(uuid)
  TO authenticated;


CREATE OR REPLACE FUNCTION public.arena_get_answer_feedback(
  p_session_id uuid,
  p_question_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_correct text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  -- The caller must already have submitted this exact question.
  IF NOT EXISTS (
    SELECT 1
      FROM public.arena_answers a
      JOIN public.arena_session_participants p
        ON p.session_id = a.session_id
       AND p.user_id = a.user_id
     WHERE a.session_id = p_session_id
       AND a.question_id = p_question_id
       AND a.user_id = v_uid
       AND NOT p.forfeited
  ) THEN
    RAISE EXCEPTION 'Submit this question before requesting its answer feedback.';
  END IF;

  SELECT q.correct_option
    INTO v_correct
    FROM public.arena_questions q
   WHERE q.id = p_question_id
     AND q.is_active;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Question unavailable.';
  END IF;

  RETURN jsonb_build_object('correct_answer', v_correct);
END;
$$;

REVOKE ALL ON FUNCTION public.arena_get_answer_feedback(uuid, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.arena_get_answer_feedback(uuid, uuid)
  TO authenticated;


-- Trigger functions are invoked by their triggers, not by client RPC calls.
REVOKE ALL ON FUNCTION public.arena_require_friend_stakes_before_start()
  FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.queue_fixit_welcome_email()
  FROM PUBLIC, anon, authenticated;
