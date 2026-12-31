BEGIN;

-- Count only distinct active questions that have actually appeared in
-- Daily Challenge, using the same track rules as Friend Challenge.
CREATE OR REPLACE FUNCTION public.arena_friend_pool_count(p_track text)
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT count(DISTINCT u.question_id)::integer
  FROM public.arena_daily_question_usage u
  JOIN public.arena_questions q ON q.id = u.question_id
  WHERE q.is_active
    AND (
      (p_track = 'art' AND q.category IN ('art','history','current_affairs'))
      OR
      (p_track = 'science' AND q.category IN ('science','history','current_affairs'))
      OR
      (p_track = 'hybrid')
    );
$$;

REVOKE ALL ON FUNCTION public.arena_friend_pool_count(text)
FROM PUBLIC, anon, authenticated;

-- Return availability for the signed-in member's own Arena track.
CREATE OR REPLACE FUNCTION public.arena_friend_pool_availability()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_track text;
  v_count integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  SELECT m.track INTO v_track
  FROM public.arena_members m
  WHERE m.user_id = auth.uid()
    AND m.is_active;

  IF v_track IS NULL THEN
    RAISE EXCEPTION 'Join FixIt Arena first.';
  END IF;

  v_count := public.arena_friend_pool_count(v_track);

  RETURN jsonb_build_object(
    'track', v_track,
    'available_count', v_count,
    'available_lengths',
      CASE
        WHEN v_count >= 50 THEN jsonb_build_array(15,25,50)
        WHEN v_count >= 25 THEN jsonb_build_array(15,25)
        WHEN v_count >= 15 THEN jsonb_build_array(15)
        ELSE '[]'::jsonb
      END
  );
END;
$$;

REVOKE ALL ON FUNCTION public.arena_friend_pool_availability()
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.arena_friend_pool_availability()
TO authenticated;

-- Prevent creating a challenge whose question pool cannot support its length.
CREATE OR REPLACE FUNCTION public.arena_create_friend_challenge(p_question_count integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_track text;
  v_state text;
  v_code text;
  v_id uuid;
  v_available integer;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  IF p_question_count NOT IN (15,25,50) THEN
    RAISE EXCEPTION 'Choose 15, 25 or 50 questions.';
  END IF;

  SELECT m.track, p.state
  INTO v_track, v_state
  FROM public.arena_members m
  JOIN public.profiles p ON p.id = m.user_id
  WHERE m.user_id = v_uid
    AND m.is_active
    AND p.locality_verified = true;

  IF v_track IS NULL THEN
    RAISE EXCEPTION 'Join Arena and verify your locality first.';
  END IF;

  v_available := public.arena_friend_pool_count(v_track);

  IF v_available < p_question_count THEN
    RAISE EXCEPTION
      'Your current track has only % distinct eligible questions. Choose a shorter match.',
      v_available;
  END IF;

  v_code := upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));

  INSERT INTO public.arena_sessions(
    owner_id,session_type,status,track,question_count,
    question_ids,invite_code,state
  )
  VALUES(
    v_uid,'friend','waiting',v_track,p_question_count,
    '{}',v_code,v_state
  )
  RETURNING id INTO v_id;

  INSERT INTO public.arena_session_participants(
    session_id,user_id,track,state,ready_at,last_seen_at
  )
  VALUES(v_id,v_uid,v_track,v_state,null,now());

  RETURN jsonb_build_object(
    'session_id',v_id,
    'invite_code',v_code
  );
END;
$$;

-- Check the actual combined track pool before accepting an invitation.
-- This happens before either player can stake points.
CREATE OR REPLACE FUNCTION public.arena_accept_friend_challenge(p_invite_code text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_s public.arena_sessions%rowtype;
  v_owner_track text;
  v_guest_track text;
  v_pool_track text;
  v_available integer;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  SELECT m.track
  INTO v_guest_track
  FROM public.arena_members m
  JOIN public.profiles p ON p.id = m.user_id
  WHERE m.user_id = v_uid
    AND m.is_active
    AND p.locality_verified = true;

  IF v_guest_track IS NULL THEN
    RAISE EXCEPTION 'Join Arena and verify your locality first.';
  END IF;

  SELECT *
  INTO v_s
  FROM public.arena_sessions
  WHERE invite_code = upper(trim(p_invite_code))
    AND session_type = 'friend'
    AND status = 'waiting'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Challenge link is invalid, expired or already started.';
  END IF;

  IF EXISTS(
    SELECT 1 FROM public.arena_session_participants
    WHERE session_id = v_s.id AND user_id = v_uid
  ) THEN
    RAISE EXCEPTION 'You are already in this challenge.';
  END IF;

  IF (
    SELECT count(*)
    FROM public.arena_session_participants
    WHERE session_id = v_s.id
  ) >= 2 THEN
    RAISE EXCEPTION 'This challenge already has two players.';
  END IF;

  IF v_s.owner_id = v_uid THEN
    RAISE EXCEPTION 'You cannot accept your own challenge.';
  END IF;

  SELECT track
  INTO v_owner_track
  FROM public.arena_session_participants
  WHERE session_id = v_s.id
    AND user_id = v_s.owner_id;

  IF v_owner_track IS NULL THEN
    RAISE EXCEPTION 'Challenge creator could not be verified.';
  END IF;

  IF v_owner_track <> 'hybrid'
     AND v_guest_track <> 'hybrid'
     AND v_owner_track <> v_guest_track THEN
    RAISE EXCEPTION 'You and your friend must use the same track.';
  END IF;

  IF v_owner_track = 'hybrid' AND v_guest_track <> 'hybrid' THEN
    v_pool_track := v_guest_track;
  ELSIF v_guest_track = 'hybrid' AND v_owner_track <> 'hybrid' THEN
    v_pool_track := v_owner_track;
  ELSE
    v_pool_track := v_owner_track;
  END IF;

  v_available := public.arena_friend_pool_count(v_pool_track);

  IF v_available < v_s.question_count THEN
    RAISE EXCEPTION
      'This match needs % distinct questions, but the combined track currently has %. No stake has been taken.',
      v_s.question_count,
      v_available;
  END IF;

  INSERT INTO public.arena_session_participants(
    session_id,user_id,track,state,last_seen_at
  )
  SELECT v_s.id,v_uid,v_guest_track,p.state,now()
  FROM public.profiles p
  WHERE p.id = v_uid;

  RETURN jsonb_build_object(
    'session',jsonb_build_object(
      'id',v_s.id,
      'status','waiting',
      'track',v_s.track,
      'question_count',v_s.question_count,
      'current_index',0
    ),
    'opponent_ready',false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.arena_create_friend_challenge(integer)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.arena_create_friend_challenge(integer)
TO authenticated;

REVOKE ALL ON FUNCTION public.arena_accept_friend_challenge(text)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.arena_accept_friend_challenge(text)
TO authenticated;

-- If both players have been inactive for five minutes, refund both stakes.
-- This is deliberately a draw/abandonment settlement, never a win.
CREATE OR REPLACE FUNCTION public.arena_friend_refund_abandoned(
  p_session_id uuid,
  p_reason text DEFAULT 'both_players_inactive'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_status text;
  v_settled timestamptz;
  v_players integer;
  v_stakes integer;
  v_stale_count integer;
BEGIN
  PERFORM pg_advisory_xact_lock(
    hashtext('arena-friend-forfeit:' || p_session_id::text)
  );

  SELECT status, friend_settled_at
  INTO v_status, v_settled
  FROM public.arena_sessions
  WHERE id = p_session_id
    AND session_type = 'friend'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Friend challenge not found.';
  END IF;

  IF v_settled IS NOT NULL THEN
    RETURN jsonb_build_object('settled',true,'already_settled',true);
  END IF;

  IF v_status <> 'in_progress' THEN
    RETURN jsonb_build_object('settled',false,'status',v_status);
  END IF;

  SELECT count(*)::integer
  INTO v_stale_count
  FROM public.arena_session_participants
  WHERE session_id = p_session_id
    AND NOT forfeited
    AND answered_count < (
      SELECT question_count
      FROM public.arena_sessions
      WHERE id = p_session_id
    )
    AND coalesce(last_seen_at,ready_at,(
      SELECT started_at
      FROM public.arena_sessions
      WHERE id = p_session_id
    ),(
      SELECT created_at
      FROM public.arena_sessions
      WHERE id = p_session_id
    )) < clock_timestamp() - interval '5 minutes';

  IF v_stale_count <> 2 THEN
    RETURN jsonb_build_object(
      'settled',false,
      'reason','both_unfinished_players_not_stale'
    );
  END IF;

  SELECT count(*)::integer
  INTO v_players
  FROM public.arena_session_participants
  WHERE session_id = p_session_id
    AND NOT forfeited;

  SELECT count(*)::integer
  INTO v_stakes
  FROM public.arena_friend_stakes
  WHERE session_id = p_session_id
    AND status = 'held';

  IF v_players <> 2 OR v_stakes <> 2 THEN
    RAISE EXCEPTION
      'Cannot refund abandoned match: expected two active players and two held stakes.';
  END IF;

  INSERT INTO public.community_points_ledger(
    user_id,points,event_type,idempotency_key,details
  )
  SELECT
    fs.user_id,
    fs.stake,
    'arena_friend_stake_return',
    'arena-both-inactive-refund:' || p_session_id::text || ':' || fs.user_id::text,
    jsonb_build_object(
      'session_id',p_session_id,
      'reason',p_reason,
      'stake_refunded',fs.stake,
      'result','abandoned_draw'
    )
  FROM public.arena_friend_stakes fs
  WHERE fs.session_id = p_session_id
    AND fs.status = 'held'
  ON CONFLICT(idempotency_key) DO NOTHING;

  UPDATE public.arena_friend_stakes
  SET status = 'returned',
      settled_at = coalesce(settled_at,clock_timestamp())
  WHERE session_id = p_session_id
    AND status = 'held';

  UPDATE public.arena_sessions
  SET status = 'forfeited',
      completed_at = coalesce(completed_at,clock_timestamp()),
      friend_settled_at = clock_timestamp()
  WHERE id = p_session_id
    AND friend_settled_at IS NULL;

  RETURN jsonb_build_object(
    'settled',true,
    'status','forfeited',
    'winner_user_id',null,
    'result','abandoned_draw',
    'stakes_refunded',2,
    'reason',p_reason
  );
END;
$$;

REVOKE ALL ON FUNCTION public.arena_friend_refund_abandoned(uuid,text)
FROM PUBLIC, anon, authenticated;

-- The heartbeat must not let the first returning player claim a win when
-- both participants were already inactive for the full timeout window.
CREATE OR REPLACE FUNCTION public.arena_friend_heartbeat(p_session_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  u uuid := auth.uid();
  s public.arena_sessions%rowtype;
  v_stale_count integer;
BEGIN
  IF u IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtext('arena-friend-forfeit:' || p_session_id::text)
  );

  SELECT *
  INTO s
  FROM public.arena_sessions
  WHERE id = p_session_id
    AND session_type = 'friend'
  FOR UPDATE;

  IF NOT FOUND OR s.status NOT IN ('waiting','in_progress')
     OR s.friend_settled_at IS NOT NULL THEN
    RAISE EXCEPTION 'This Friend Challenge is no longer active.';
  END IF;

  IF NOT EXISTS(
    SELECT 1
    FROM public.arena_session_participants
    WHERE session_id = p_session_id
      AND user_id = u
      AND NOT forfeited
  ) THEN
    RAISE EXCEPTION 'Not an active participant.';
  END IF;

  IF s.status = 'in_progress' THEN
    SELECT count(*)::integer
    INTO v_stale_count
    FROM public.arena_session_participants
    WHERE session_id = p_session_id
      AND NOT forfeited
      AND answered_count < s.question_count
      AND coalesce(last_seen_at,ready_at,s.started_at,s.created_at)
          < clock_timestamp() - interval '5 minutes';

    IF v_stale_count >= 2 THEN
      RETURN public.arena_friend_refund_abandoned(
        p_session_id,'both_players_inactive_5m'
      );
    END IF;
  END IF;

  UPDATE public.arena_session_participants
  SET last_seen_at = clock_timestamp()
  WHERE session_id = p_session_id
    AND user_id = u
    AND NOT forfeited;

  RETURN jsonb_build_object('ok',true,'server_time',clock_timestamp());
END;
$$;

-- Status checks apply the same both-inactive rule before considering a
-- single inactive opponent to have forfeited.
CREATE OR REPLACE FUNCTION public.arena_friend_status(p_session_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  u uuid := auth.uid();
  s public.arena_sessions%rowtype;
  stale uuid;
  v_stale_count integer := 0;
  v_both boolean := false;
  opp_forfeited boolean := false;
  last_activity timestamptz;
  final_status text;
  abandoned boolean := false;
BEGIN
  IF u IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtext('arena-friend-forfeit:' || p_session_id::text)
  );

  SELECT *
  INTO s
  FROM public.arena_sessions
  WHERE id = p_session_id
    AND session_type = 'friend'
  FOR UPDATE;

  IF NOT FOUND OR NOT EXISTS(
    SELECT 1
    FROM public.arena_session_participants
    WHERE session_id = p_session_id
      AND user_id = u
  ) THEN
    RAISE EXCEPTION 'You are not a participant in this challenge.';
  END IF;

  IF s.status = 'waiting' THEN
    SELECT greatest(
      s.created_at,
      coalesce(max(coalesce(p.last_seen_at,p.ready_at)),s.created_at)
    )
    INTO last_activity
    FROM public.arena_session_participants p
    WHERE p.session_id = p_session_id;

    IF clock_timestamp() >= last_activity + interval '30 minutes' THEN
      PERFORM public.arena_friend_settle_forfeit(
        p_session_id,u,'waiting_challenge_expired_30m'
      );
    END IF;

  ELSIF s.status = 'in_progress' THEN
    SELECT count(*)::integer
    INTO v_stale_count
    FROM public.arena_session_participants p
    WHERE p.session_id = p_session_id
      AND NOT p.forfeited
      AND p.answered_count < s.question_count
      AND coalesce(p.last_seen_at,p.ready_at,s.started_at,s.created_at)
          < clock_timestamp() - interval '5 minutes';

    IF v_stale_count >= 2 THEN
      PERFORM public.arena_friend_refund_abandoned(
        p_session_id,'both_players_inactive_5m'
      );
      abandoned := true;
    ELSE
      SELECT p.user_id
      INTO stale
      FROM public.arena_session_participants p
      WHERE p.session_id = p_session_id
        AND p.user_id <> u
        AND NOT p.forfeited
        AND p.answered_count < s.question_count
        AND coalesce(p.last_seen_at,p.ready_at,s.started_at,s.created_at)
            < clock_timestamp() - interval '5 minutes'
      ORDER BY p.user_id
      LIMIT 1
      FOR UPDATE;

      IF stale IS NOT NULL THEN
        PERFORM public.arena_friend_settle_forfeit(
          p_session_id,stale,'automatic_inactivity_timeout_5m'
        );
      END IF;
    END IF;
  END IF;

  SELECT status
  INTO final_status
  FROM public.arena_sessions
  WHERE id = p_session_id;

  SELECT count(*) = 2
  INTO v_both
  FROM public.arena_session_participants
  WHERE session_id = p_session_id
    AND ready_at IS NOT NULL
    AND NOT forfeited;

  SELECT EXISTS(
    SELECT 1
    FROM public.arena_session_participants
    WHERE session_id = p_session_id
      AND user_id <> u
      AND forfeited
  )
  INTO opp_forfeited;

  RETURN jsonb_build_object(
    'both_ready',coalesce(v_both,false),
    'opponent_forfeited',coalesce(opp_forfeited,false),
    'both_inactive',abandoned,
    'status',final_status
  );
END;
$$;

-- Extend the existing minute cron job to settle both-inactive live matches.
CREATE OR REPLACE FUNCTION public.arena_expire_waiting_challenges()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  n integer := 0;
  v_stale_count integer;
BEGIN
  -- Waiting-room expiry retains the existing 30-minute cancellation rule.
  FOR r IN
    SELECT s.id,s.owner_id
    FROM public.arena_sessions s
    WHERE s.session_type = 'friend'
      AND s.status = 'waiting'
      AND s.created_at <= clock_timestamp() - interval '30 minutes'
      AND NOT EXISTS(
        SELECT 1
        FROM public.arena_session_participants p
        WHERE p.session_id = s.id
          AND coalesce(p.last_seen_at,p.ready_at,s.created_at)
              > clock_timestamp() - interval '30 minutes'
      )
    ORDER BY s.created_at
    LIMIT 200
  LOOP
    PERFORM public.arena_friend_settle_forfeit(
      r.id,r.owner_id,'waiting_challenge_expired_30m'
    );
    n := n + 1;
  END LOOP;

  -- Live matches with both players inactive are refunded, never awarded.
  FOR r IN
    SELECT s.id
    FROM public.arena_sessions s
    WHERE s.session_type = 'friend'
      AND s.status = 'in_progress'
      AND s.friend_settled_at IS NULL
      AND (
        SELECT count(*)::integer
        FROM public.arena_session_participants p
        WHERE p.session_id = s.id
          AND NOT p.forfeited
          AND p.answered_count < s.question_count
          AND coalesce(p.last_seen_at,p.ready_at,s.started_at,s.created_at)
              < clock_timestamp() - interval '5 minutes'
      ) >= 2
    ORDER BY s.started_at
    LIMIT 200
  LOOP
    PERFORM public.arena_friend_refund_abandoned(
      r.id,'both_players_inactive_5m'
    );
    n := n + 1;
  END LOOP;

  RETURN n;
END;
$$;

REVOKE ALL ON FUNCTION public.arena_friend_status(uuid)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.arena_friend_status(uuid)
TO authenticated;

REVOKE ALL ON FUNCTION public.arena_friend_heartbeat(uuid)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.arena_friend_heartbeat(uuid)
TO authenticated;

COMMIT;
