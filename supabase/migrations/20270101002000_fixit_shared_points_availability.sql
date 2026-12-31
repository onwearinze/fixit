BEGIN;

-- One balance calculation for both transfers and Arena friend stakes.
-- Transferable points remain limited to qualifying report-linked points.
-- Arena stake debits reduce that balance; returns and wins restore it.
CREATE OR REPLACE FUNCTION public.fixit_transferable_points_available(p_user_id uuid)
RETURNS numeric(14,2)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  WITH qualifying_lots AS (
    SELECT
      l.report_id,
      coalesce(l.details->>'origin_event_type', l.event_type) AS origin_event_type,
      coalesce(
        nullif(l.details->>'origin_user_id', '')::uuid,
        l.user_id
      ) AS origin_user_id,
      sum(l.points)::numeric(14,2) AS amount
    FROM public.community_points_ledger l
    JOIN public.needs n ON n.id = l.report_id
    WHERE l.user_id = p_user_id
      AND l.report_id IS NOT NULL
      AND (
        n.status IN ('verified', 'verified_qualified')
        OR (
          n.status = 'rejected'
          AND coalesce(l.details->>'origin_event_type', l.event_type)
              IN ('challenge_submitted', 'challenge_upheld')
          AND EXISTS (
            SELECT 1
            FROM public.need_votes v
            WHERE v.need_id = n.id
              AND v.user_id = coalesce(
                nullif(l.details->>'origin_user_id', '')::uuid,
                l.user_id
              )
              AND v.vote = 'challenge'
          )
        )
      )
    GROUP BY
      l.report_id,
      coalesce(l.details->>'origin_event_type', l.event_type),
      coalesce(
        nullif(l.details->>'origin_user_id', '')::uuid,
        l.user_id
      )
  ),
  report_balance AS (
    SELECT coalesce(sum(amount), 0)::numeric(14,2) AS amount
    FROM qualifying_lots
  ),
  arena_adjustments AS (
    SELECT coalesce(sum(points), 0)::numeric(14,2) AS amount
    FROM public.community_points_ledger
    WHERE user_id = p_user_id
      AND event_type IN (
        'arena_friend_stake_out',
        'arena_friend_stake_return',
        'arena_friend_win'
      )
  )
  SELECT greatest(
    0,
    (SELECT amount FROM report_balance)
      + (SELECT amount FROM arena_adjustments)
  )::numeric(14,2);
$function$;

REVOKE ALL ON FUNCTION
  public.fixit_transferable_points_available(uuid)
FROM PUBLIC, anon, authenticated;


-- Replace the stake function so it shares the same lock and balance
-- calculation as points transfers.
CREATE OR REPLACE FUNCTION public.arena_friend_hold_stake(p_session_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  u uuid := auth.uid();
  bal numeric(14,2);
BEGIN
  IF u IS NULL THEN
    RAISE EXCEPTION 'Sign in first.';
  END IF;

  -- Shared lock namespace: transfers and stakes cannot race each other.
  PERFORM pg_advisory_xact_lock(hashtext('fixit-points:' || u::text));

  PERFORM 1
  FROM public.arena_sessions
  WHERE id = p_session_id
    AND session_type = 'friend'
    AND status = 'waiting'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Friend challenge is not waiting.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.arena_session_participants
    WHERE session_id = p_session_id
      AND user_id = u
      AND NOT forfeited
  ) THEN
    RAISE EXCEPTION 'You are not an active participant.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.arena_friend_stakes
    WHERE session_id = p_session_id
      AND user_id = u
  ) THEN
    RETURN jsonb_build_object(
      'held', true,
      'already_held', true
    );
  END IF;

  bal := public.fixit_transferable_points_available(u);

  IF bal < 5.00 THEN
    RAISE EXCEPTION
      'Insufficient available qualifying points for the 5.00 stake.';
  END IF;

  INSERT INTO public.community_points_ledger (
    user_id, points, event_type, idempotency_key, details
  )
  VALUES (
    u,
    -5.00,
    'arena_friend_stake_out',
    'arena-stake-out:' || p_session_id::text || ':' || u::text,
    jsonb_build_object('session_id', p_session_id, 'stake', 5.00)
  )
  ON CONFLICT (idempotency_key) DO NOTHING;

  INSERT INTO public.arena_friend_stakes (
    session_id, user_id, stake, status
  )
  VALUES (p_session_id, u, 5.00, 'held');

  RETURN jsonb_build_object(
    'held', true,
    'stake', 5.00,
    'available_after_stake', bal - 5.00
  );
END
$function$;


-- Replace points transfer with the same shared lock and shared balance.
-- Preserve the existing lot allocation and paired ledger entries.
CREATE OR REPLACE FUNCTION public.transfer_fixit_points(
  p_recipient_public_id text,
  p_points integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = 'public'
AS $function$
DECLARE
  recipient uuid;
  lot record;
  remaining integer;
  take_amount integer;
  available numeric(14,2);
  flags_enabled boolean;
  sender_verified boolean;
  transfer_ref uuid := gen_random_uuid();
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in to transfer points.';
  END IF;

  IF p_points IS NULL OR p_points < 1 OR p_points > 100000 THEN
    RAISE EXCEPTION 'Enter a transfer amount between 1 and 100,000 points.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.fixit_feature_flags
    WHERE key = 'rewards_emergency_stop'
      AND enabled
  ) THEN
    RAISE EXCEPTION 'Reward transfers are temporarily paused.';
  END IF;

  SELECT enabled
  INTO flags_enabled
  FROM public.fixit_feature_flags
  WHERE key = 'points_transfers_enabled';

  IF coalesce(flags_enabled, false) = false THEN
    RAISE EXCEPTION 'Points transfers are not currently available.';
  END IF;

  SELECT locality_verified
  INTO sender_verified
  FROM public.profiles
  WHERE id = auth.uid();

  IF NOT coalesce(sender_verified, false) THEN
    RAISE EXCEPTION
      'Your locality must be verified before transferring points.';
  END IF;

  SELECT id
  INTO recipient
  FROM public.profiles
  WHERE public_id = upper(trim(p_recipient_public_id));

  IF recipient IS NULL THEN
    RAISE EXCEPTION 'That FixIt ID could not be found.';
  END IF;

  IF recipient = auth.uid() THEN
    RAISE EXCEPTION 'You cannot transfer points to yourself.';
  END IF;

  -- Exactly the same lock used by arena_friend_hold_stake.
  PERFORM pg_advisory_xact_lock(
    hashtext('fixit-points:' || auth.uid()::text)
  );

  available :=
    public.fixit_transferable_points_available(auth.uid());

  IF available < p_points THEN
    RAISE EXCEPTION
      'Insufficient available qualifying points. Held or lost Arena stakes reduce your transferable balance.';
  END IF;

  remaining := p_points;

  FOR lot IN
    SELECT
      l.report_id,
      coalesce(l.details->>'origin_event_type', l.event_type)
        AS origin_event_type,
      coalesce(
        nullif(l.details->>'origin_user_id', '')::uuid,
        l.user_id
      ) AS origin_user_id,
      sum(l.points)::numeric(14,2) AS amount
    FROM public.community_points_ledger l
    JOIN public.needs n ON n.id = l.report_id
    WHERE l.user_id = auth.uid()
      AND l.report_id IS NOT NULL
      AND (
        n.status IN ('verified', 'verified_qualified')
        OR (
          n.status = 'rejected'
          AND coalesce(l.details->>'origin_event_type', l.event_type)
              IN ('challenge_submitted', 'challenge_upheld')
          AND EXISTS (
            SELECT 1
            FROM public.need_votes v
            WHERE v.need_id = n.id
              AND v.user_id = coalesce(
                nullif(l.details->>'origin_user_id', '')::uuid,
                l.user_id
              )
              AND v.vote = 'challenge'
          )
        )
      )
    GROUP BY
      l.report_id,
      coalesce(l.details->>'origin_event_type', l.event_type),
      coalesce(
        nullif(l.details->>'origin_user_id', '')::uuid,
        l.user_id
      )
    HAVING sum(l.points) > 0
    ORDER BY l.report_id, origin_event_type
  LOOP
    EXIT WHEN remaining <= 0;

    take_amount := least(remaining, floor(lot.amount)::integer);

    IF take_amount <= 0 THEN
      CONTINUE;
    END IF;

    INSERT INTO public.community_points_ledger (
      user_id, points, event_type, report_id, related_user_id,
      idempotency_key, details
    )
    VALUES (
      auth.uid(),
      -take_amount,
      'points_transfer_out',
      lot.report_id,
      recipient,
      'transfer-out:' || transfer_ref || ':' ||
        lot.report_id || ':' || lot.origin_event_type,
      jsonb_build_object(
        'origin_event_type', lot.origin_event_type,
        'origin_user_id', lot.origin_user_id,
        'transfer_ref', transfer_ref
      )
    );

    INSERT INTO public.community_points_ledger (
      user_id, points, event_type, report_id, related_user_id,
      idempotency_key, details
    )
    VALUES (
      recipient,
      take_amount,
      'points_transfer_in',
      lot.report_id,
      auth.uid(),
      'transfer-in:' || transfer_ref || ':' ||
        lot.report_id || ':' || lot.origin_event_type,
      jsonb_build_object(
        'origin_event_type', lot.origin_event_type,
        'origin_user_id', lot.origin_user_id,
        'transfer_ref', transfer_ref,
        'sender_public_id',
          (SELECT public_id FROM public.profiles WHERE id = auth.uid())
      )
    );

    remaining := remaining - take_amount;
  END LOOP;

  IF remaining <> 0 THEN
    RAISE EXCEPTION
      'The qualifying balance changed during transfer. Please retry.';
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'message', 'Qualifying points transferred successfully.'
  );
END
$function$;

REVOKE ALL ON FUNCTION
  public.transfer_fixit_points(text, integer)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  public.transfer_fixit_points(text, integer)
TO authenticated;

REVOKE ALL ON FUNCTION
  public.arena_friend_hold_stake(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  public.arena_friend_hold_stake(uuid)
TO authenticated;

COMMIT;
