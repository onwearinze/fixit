-- Batch 2 second patch:
-- Serialize all negative ledger entries, secure client ledger access,
-- and bring the idempotent three-argument transfer route under the
-- same qualifying-balance and locking rules.

CREATE OR REPLACE FUNCTION private.fixit_lock_points_debit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.points < 0 THEN
    PERFORM pg_advisory_xact_lock(
      hashtext('fixit-points:' || NEW.user_id::text)
    );
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.fixit_lock_points_debit()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS fixit_lock_points_debit
  ON public.community_points_ledger;

CREATE TRIGGER fixit_lock_points_debit
BEFORE INSERT ON public.community_points_ledger
FOR EACH ROW
WHEN (NEW.points < 0)
EXECUTE FUNCTION private.fixit_lock_points_debit();

-- The ledger is append-only for application clients.
-- Server-side SECURITY DEFINER functions and service_role retain access.
REVOKE INSERT, UPDATE, DELETE
  ON public.community_points_ledger FROM anon, authenticated;

REVOKE SELECT
  ON public.community_points_ledger FROM anon;

-- Keep the administrative reversal serialised with transfers and stakes.
CREATE OR REPLACE FUNCTION public.admin_revoke_referral(
  p_referral_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.fixit_referrals%rowtype;
BEGIN
  IF auth.uid() IS NULL
     OR NOT public.is_admin()
     OR coalesce(auth.jwt()->>'aal','aal1') <> 'aal2' THEN
    RAISE EXCEPTION 'Administrator authenticator verification (AAL2) is required.';
  END IF;

  IF length(trim(coalesce(p_reason,''))) NOT BETWEEN 20 AND 500 THEN
    RAISE EXCEPTION 'Provide a specific revocation reason of 20 to 500 characters.';
  END IF;

  SELECT *
    INTO r
    FROM public.fixit_referrals
   WHERE id = p_referral_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Referral record not found.';
  END IF;

  IF r.status <> 'qualified' OR r.points_awarded <> 3 THEN
    RAISE EXCEPTION 'Only an active qualified referral reward can be revoked.';
  END IF;

  -- Same lock used by transfers, Arena stakes and the ledger debit trigger.
  PERFORM pg_advisory_xact_lock(
    hashtext('fixit-points:' || r.referrer_id::text)
  );

  UPDATE public.fixit_referrals
     SET status = 'revoked',
         points_awarded = 0,
         revoked_at = now(),
         revoked_by = auth.uid(),
         revocation_reason = trim(p_reason)
   WHERE id = r.id;

  INSERT INTO public.community_points_ledger(
    user_id, points, event_type, related_user_id, idempotency_key, details
  )
  VALUES (
    r.referrer_id, -3, 'referral_revoked', r.referred_user_id,
    'referral-revoked:' || r.id::text,
    jsonb_build_object(
      'referral_id', r.id,
      'reason', trim(p_reason),
      'revoked_by', auth.uid()
    )
  )
  ON CONFLICT (idempotency_key) DO NOTHING;

  INSERT INTO public.fixit_admin_audit_log(
    actor_id, action, target_key, old_value, new_value
  )
  VALUES (
    auth.uid(),
    'referral_reward_revoked',
    r.id::text,
    jsonb_build_object('status','qualified','points',3),
    jsonb_build_object(
      'status','revoked',
      'points',0,
      'reason',trim(p_reason)
    )
  );

  INSERT INTO public.community_notifications(user_id,kind,title,message)
  VALUES (
    r.referrer_id,
    'referral_revoked',
    'Referral reward revoked',
    'An administrator has revoked a referral reward following a fraud review. Contact FixIt support if you believe this was an error.'
  );

  RETURN jsonb_build_object(
    'success',true,
    'message','Referral reward revoked and recorded in the audit log.'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_revoke_referral(uuid,text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_revoke_referral(uuid,text)
  TO authenticated;

-- Repair the idempotent three-argument transfer overload.
-- It now uses the same qualifying-balance helper as the two-argument route.
CREATE OR REPLACE FUNCTION public.transfer_fixit_points(
  p_recipient_public_id text,
  p_points integer,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_sender uuid := auth.uid();
  v_recipient uuid;
  v_existing public.fixit_points_transfer_requests%rowtype;
  v_available numeric(14,2);
  v_remaining integer;
  v_take integer;
  v_lot record;
BEGIN
  IF v_sender IS NULL THEN
    RAISE EXCEPTION 'Sign in to transfer points.';
  END IF;

  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'A transfer request reference is required.';
  END IF;

  IF p_points IS NULL OR p_points < 1 OR p_points > 100000 THEN
    RAISE EXCEPTION 'Enter a transfer amount between 1 and 100,000 points.';
  END IF;

  SELECT *
    INTO v_existing
    FROM public.fixit_points_transfer_requests
   WHERE id = p_request_id
     AND sender_id = v_sender;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'success',true,
      'message','This transfer was already processed.',
      'transfer_id',v_existing.id
    );
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.fixit_feature_flags
     WHERE key = 'rewards_emergency_stop' AND enabled
  ) THEN
    RAISE EXCEPTION 'Reward transfers are temporarily paused.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.fixit_feature_flags
     WHERE key = 'points_transfers_enabled' AND enabled
  ) THEN
    RAISE EXCEPTION 'Points transfers are not currently available.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.fixit_feature_flags
     WHERE key = 'public_id_enabled' AND enabled
  ) THEN
    RAISE EXCEPTION 'Public FixIt IDs are currently disabled.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
     WHERE id = v_sender AND locality_verified = true
  ) THEN
    RAISE EXCEPTION 'Your locality must be verified before transferring points.';
  END IF;

  SELECT id
    INTO v_recipient
    FROM public.profiles
   WHERE public_id = upper(trim(p_recipient_public_id));

  IF v_recipient IS NULL THEN
    RAISE EXCEPTION 'That FixIt ID could not be found.';
  END IF;

  IF v_recipient = v_sender THEN
    RAISE EXCEPTION 'You cannot transfer points to yourself.';
  END IF;

  -- Acquire both user locks in deterministic order to prevent deadlocks.
  IF v_sender::text < v_recipient::text THEN
    PERFORM pg_advisory_xact_lock(hashtext('fixit-points:' || v_sender::text));
    PERFORM pg_advisory_xact_lock(hashtext('fixit-points:' || v_recipient::text));
  ELSE
    PERFORM pg_advisory_xact_lock(hashtext('fixit-points:' || v_recipient::text));
    PERFORM pg_advisory_xact_lock(hashtext('fixit-points:' || v_sender::text));
  END IF;

  SELECT *
    INTO v_existing
    FROM public.fixit_points_transfer_requests
   WHERE id = p_request_id
     AND sender_id = v_sender;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'success',true,
      'message','This transfer was already processed.',
      'transfer_id',v_existing.id
    );
  END IF;

  v_available := public.fixit_transferable_points_available(v_sender);

  IF v_available < p_points THEN
    RAISE EXCEPTION
      'Insufficient available qualifying points. Held or lost Arena stakes reduce your transferable balance.';
  END IF;

  -- Reserve the request ID in this transaction. Any later error rolls this
  -- insert and all ledger entries back together.
  INSERT INTO public.fixit_points_transfer_requests(
    id, sender_id, recipient_id, points
  )
  VALUES (p_request_id, v_sender, v_recipient, p_points);

  v_remaining := p_points;

  FOR v_lot IN
    SELECT
      l.report_id,
      CASE
        WHEN coalesce(l.details->>'origin_event_type',l.event_type)
             = 'rejected_report_support_reversal'
          THEN 'support_given'
        WHEN coalesce(l.details->>'origin_event_type',l.event_type)
             = 'challenge_upheld'
          THEN 'challenge_submitted'
        ELSE coalesce(l.details->>'origin_event_type',l.event_type)
      END AS origin_event_type,
      coalesce(
        nullif(l.details->>'origin_user_id','')::uuid,
        l.user_id
      ) AS origin_user_id,
      sum(l.points)::numeric(14,2) AS amount
    FROM public.community_points_ledger l
    JOIN public.needs n ON n.id = l.report_id
    WHERE l.user_id = v_sender
      AND l.report_id IS NOT NULL
      AND (
        n.status::text IN ('verified','verified_qualified')
        OR (
          n.status::text = 'rejected'
          AND CASE
            WHEN coalesce(l.details->>'origin_event_type',l.event_type)
                 = 'rejected_report_support_reversal'
              THEN 'support_given'
            WHEN coalesce(l.details->>'origin_event_type',l.event_type)
                 = 'challenge_upheld'
              THEN 'challenge_submitted'
            ELSE coalesce(l.details->>'origin_event_type',l.event_type)
          END = 'challenge_submitted'
          AND EXISTS (
            SELECT 1
              FROM public.need_votes nv
             WHERE nv.need_id = n.id
               AND nv.user_id = coalesce(
                 nullif(l.details->>'origin_user_id','')::uuid,
                 l.user_id
               )
               AND nv.vote::text = 'challenge'
          )
        )
      )
    GROUP BY
      l.report_id,
      CASE
        WHEN coalesce(l.details->>'origin_event_type',l.event_type)
             = 'rejected_report_support_reversal'
          THEN 'support_given'
        WHEN coalesce(l.details->>'origin_event_type',l.event_type)
             = 'challenge_upheld'
          THEN 'challenge_submitted'
        ELSE coalesce(l.details->>'origin_event_type',l.event_type)
      END,
      coalesce(
        nullif(l.details->>'origin_user_id','')::uuid,
        l.user_id
      )
    HAVING sum(l.points) > 0
    ORDER BY l.report_id, origin_event_type
  LOOP
    EXIT WHEN v_remaining <= 0;

    v_take := least(
      v_remaining,
      floor(v_lot.amount)::integer
    );

    IF v_take <= 0 THEN
      CONTINUE;
    END IF;

    INSERT INTO public.community_points_ledger(
      user_id, points, event_type, report_id, related_user_id,
      idempotency_key, details
    )
    VALUES (
      v_sender,
      -v_take,
      'points_transfer_out',
      v_lot.report_id,
      v_recipient,
      'transfer-out:' || p_request_id::text || ':' ||
        v_lot.report_id::text || ':' || v_lot.origin_event_type,
      jsonb_build_object(
        'origin_event_type',v_lot.origin_event_type,
        'origin_user_id',v_lot.origin_user_id,
        'transfer_ref',p_request_id
      )
    );

    INSERT INTO public.community_points_ledger(
      user_id, points, event_type, report_id, related_user_id,
      idempotency_key, details
    )
    VALUES (
      v_recipient,
      v_take,
      'points_transfer_in',
      v_lot.report_id,
      v_sender,
      'transfer-in:' || p_request_id::text || ':' ||
        v_lot.report_id::text || ':' || v_lot.origin_event_type,
      jsonb_build_object(
        'origin_event_type',v_lot.origin_event_type,
        'origin_user_id',v_lot.origin_user_id,
        'transfer_ref',p_request_id,
        'counterparty_public_id',
          (SELECT public_id FROM public.profiles WHERE id = v_sender)
      )
    );

    v_remaining := v_remaining - v_take;
  END LOOP;

  IF v_remaining <> 0 THEN
    RAISE EXCEPTION
      'The qualifying balance changed during transfer. No transfer was completed; please retry.';
  END IF;

  RETURN jsonb_build_object(
    'success',true,
    'message','Qualifying points transferred successfully.',
    'transfer_id',p_request_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.transfer_fixit_points(text,integer,uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.transfer_fixit_points(text,integer,uuid)
  TO authenticated;

-- Explicitly retain the intended permissions on the two-argument route.
REVOKE ALL ON FUNCTION public.transfer_fixit_points(text,integer)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.transfer_fixit_points(text,integer)
  TO authenticated;

COMMENT ON TRIGGER fixit_lock_points_debit
ON public.community_points_ledger IS
'Serializes negative points ledger entries using the shared FixIt points lock.';
