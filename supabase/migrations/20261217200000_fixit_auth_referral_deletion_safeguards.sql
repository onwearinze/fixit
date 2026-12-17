-- FixIt 9ja: preserve sessions through transient network failures (frontend),
-- reverse referral rewards when the referred account is deleted, and reserve deleted
-- account emails for seven days. Also make locality verification prompts conditional
-- on automatic GPS success and enforce the 180-day profile edit reset server-side.

CREATE SCHEMA IF NOT EXISTS private;

CREATE TABLE IF NOT EXISTS private.deleted_account_email_blocks (
  email_normalized text PRIMARY KEY,
  provider text NOT NULL DEFAULT 'email',
  deleted_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '7 days'),
  CONSTRAINT deleted_account_email_blocks_email_nonempty CHECK (length(email_normalized) > 3),
  CONSTRAINT deleted_account_email_blocks_expiry CHECK (expires_at > deleted_at)
);
ALTER TABLE private.deleted_account_email_blocks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO supabase_auth_admin;
REVOKE ALL ON TABLE private.deleted_account_email_blocks FROM PUBLIC, anon, authenticated, supabase_auth_admin;

-- Runs for every auth.users deletion, including deletions made from the Supabase dashboard.
CREATE OR REPLACE FUNCTION private.fixit_capture_deleted_account()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_email text;
  v_provider text;
  r record;
BEGIN
  v_email := lower(trim(coalesce(OLD.email, '')));
  v_provider := coalesce(nullif(OLD.raw_app_meta_data->>'provider',''), 'email');

  IF v_email <> '' THEN
    INSERT INTO private.deleted_account_email_blocks(email_normalized, provider, deleted_at, expires_at)
    VALUES (v_email, v_provider, now(), now() + interval '7 days')
    ON CONFLICT (email_normalized) DO UPDATE
      SET provider = EXCLUDED.provider,
          deleted_at = EXCLUDED.deleted_at,
          expires_at = EXCLUDED.expires_at;
  END IF;

  -- Qualified referrals are reversed with an auditable negative ledger entry.
  FOR r IN
    SELECT id, referrer_id, referred_user_id, referral_code
    FROM public.fixit_referrals
    WHERE referred_user_id = OLD.id AND status = 'qualified' AND points_awarded = 3
    FOR UPDATE
  LOOP
    UPDATE public.fixit_referrals
    SET status = 'revoked', points_awarded = 0, revoked_at = now(), revoked_by = NULL,
        revocation_reason = 'Referred account deleted; referral reward reversed.'
    WHERE id = r.id;

    INSERT INTO public.community_points_ledger
      (user_id, points, event_type, related_user_id, idempotency_key, details)
    VALUES
      (r.referrer_id, -3, 'referral_revoked', OLD.id,
       'referral-revoked:' || r.id::text,
       jsonb_build_object('referral_id', r.id,
         'reason', 'Referred account deleted; referral reward reversed.',
         'reversal_source', 'referred_account_deletion',
         'referral_code', r.referral_code))
    ON CONFLICT (idempotency_key) DO NOTHING;

    INSERT INTO public.community_notifications(user_id, kind, title, message)
    VALUES (r.referrer_id, 'referral_revoked', 'Referral reward reversed',
      'A referred account was deleted. The 3 referral points previously awarded for that account have been reversed.')
    ON CONFLICT DO NOTHING;
  END LOOP;

  -- Pending referrals are also marked lost, but no points are reversed because none were earned.
  UPDATE public.fixit_referrals
  SET status = 'revoked', points_awarded = 0, revoked_at = now(), revoked_by = NULL,
      revocation_reason = 'Referred account deleted before qualification.'
  WHERE referred_user_id = OLD.id AND status = 'pending';

  RETURN OLD;
END;
$function$;
REVOKE ALL ON FUNCTION private.fixit_capture_deleted_account() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.fixit_capture_deleted_account() TO supabase_auth_admin;
DROP TRIGGER IF EXISTS fixit_capture_deleted_account ON auth.users;
CREATE TRIGGER fixit_capture_deleted_account
BEFORE DELETE ON auth.users
FOR EACH ROW EXECUTE FUNCTION private.fixit_capture_deleted_account();

-- Enforce the seven-day block at the database boundary for email and OAuth account creation.
-- The UI maps this stable marker to the requested short message for each signup method.
CREATE OR REPLACE FUNCTION private.fixit_block_recently_deleted_email()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_email text;
BEGIN
  v_email := lower(trim(coalesce(NEW.email, '')));
  IF v_email <> '' AND EXISTS (
    SELECT 1 FROM private.deleted_account_email_blocks b
    WHERE b.email_normalized = v_email AND b.expires_at > now()
  ) THEN
    RAISE EXCEPTION 'FIXIT_DELETED_EMAIL_COOLDOWN: this email cannot create a new account for seven days after deletion.'
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION private.fixit_block_recently_deleted_email() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.fixit_block_recently_deleted_email() TO supabase_auth_admin;
DROP TRIGGER IF EXISTS fixit_block_recently_deleted_email ON auth.users;
CREATE TRIGGER fixit_block_recently_deleted_email
BEFORE INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION private.fixit_block_recently_deleted_email();

-- Purge expired email reservations every minute. The address is retained only for seven days.
SELECT cron.unschedule(jobid) FROM cron.job WHERE jobname = 'fixit-deleted-email-block-cleanup';
SELECT cron.schedule(
  'fixit-deleted-email-block-cleanup',
  '* * * * *',
  $$DELETE FROM private.deleted_account_email_blocks WHERE expires_at <= now();$$
);

-- Every profile edit consumes the 180-day edit allowance and removes locality verification,
-- even when the user changes only their display name. This is enforced server-side.
CREATE OR REPLACE FUNCTION public.update_my_profile(
  p_display_name text, p_state text, p_lga text, p_community text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = 'public'
AS $function$
DECLARE
  v_profile public.profiles%ROWTYPE;
  v_locality_changed boolean;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'You must be signed in.'; END IF;
  IF length(trim(coalesce(p_display_name,''))) < 2 OR length(trim(p_display_name)) > 60 THEN
    RAISE EXCEPTION 'Display name must be between 2 and 60 characters.';
  END IF;
  IF trim(coalesce(p_state,'')) = '' OR trim(coalesce(p_lga,'')) = '' OR trim(coalesce(p_community,'')) = '' THEN
    RAISE EXCEPTION 'State, LGA and community are required.';
  END IF;
  SELECT * INTO v_profile FROM public.profiles WHERE id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Your profile could not be found.'; END IF;

  v_locality_changed := lower(trim(v_profile.state)) IS DISTINCT FROM lower(trim(p_state))
    OR lower(trim(v_profile.lga)) IS DISTINCT FROM lower(trim(p_lga))
    OR lower(trim(v_profile.community)) IS DISTINCT FROM lower(trim(p_community));

  IF v_profile.display_name = trim(p_display_name) AND NOT v_locality_changed THEN
    RETURN jsonb_build_object('success', true, 'unchanged', true,
      'locality_changed', false, 'locality_verified', v_profile.locality_verified);
  END IF;

  IF v_profile.last_profile_edit_at IS NOT NULL
     AND v_profile.last_profile_edit_at > now() - interval '180 days' THEN
    RAISE EXCEPTION 'Profile editing is available once every 180 days.';
  END IF;

  UPDATE public.profiles
  SET display_name = trim(p_display_name), state = trim(p_state), lga = trim(p_lga),
      community = trim(p_community), locality_verified = false,
      locality_verification_level = 'none', last_profile_edit_at = now(), updated_at = now()
  WHERE id = auth.uid();

  RETURN jsonb_build_object('success', true, 'locality_changed', v_locality_changed,
    'locality_verified', false, 'verification_reset', true);
END;
$function$;

-- Automatic GPS matches do not require a manual explanation. If no match is found,
-- the first call returns manual_explanation_required without creating a pending request.
CREATE OR REPLACE FUNCTION public.submit_locality_location_request(
  p_evidence_note text,
  p_latitude double precision DEFAULT NULL,
  p_longitude double precision DEFAULT NULL,
  p_accuracy_m double precision DEFAULT NULL,
  p_location_captured_at timestamptz DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = 'public', 'extensions'
AS $function$
DECLARE
  prof public.profiles%ROWTYPE;
  ward_record public.nigeria_ward_boundaries%ROWTYPE;
  lga_record public.nigeria_lga_boundaries%ROWTYPE;
  request_id uuid;
  verified_level text := 'none';
  point_geom geometry;
  boundary_margin_m double precision;
  evidence_value text;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Please sign in first.'; END IF;
  SELECT * INTO prof FROM public.profiles WHERE id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'User profile not found.'; END IF;

  IF p_latitude BETWEEN -90 AND 90 AND p_longitude BETWEEN -180 AND 180
     AND p_accuracy_m > 0 AND p_accuracy_m <= 2500
     AND p_location_captured_at >= now() - interval '5 minutes'
     AND p_location_captured_at <= now() + interval '1 minute' THEN
    point_geom := ST_SetSRID(ST_MakePoint(p_longitude, p_latitude), 4326);
    SELECT * INTO ward_record FROM public.nigeria_ward_boundaries w
    WHERE w.boundary IS NOT NULL AND ST_Covers(w.boundary, point_geom) LIMIT 1;

    IF FOUND AND lower(trim(prof.state)) = lower(trim(ward_record.state))
       AND lower(trim(prof.lga)) = lower(trim(ward_record.lga))
       AND lower(trim(prof.community)) = lower(trim(ward_record.ward))
       AND p_accuracy_m <= 100 THEN
      verified_level := 'community';
    ELSE
      SELECT * INTO lga_record FROM public.nigeria_lga_boundaries l
      WHERE lower(trim(l.state_name)) = lower(trim(prof.state))
        AND lower(trim(l.lga_name)) = lower(trim(prof.lga))
        AND ST_Covers(l.boundary, point_geom) LIMIT 1;
      IF FOUND THEN
        SELECT ST_Distance(point_geom::geography, ST_Boundary(lga_record.boundary)::geography)
          INTO boundary_margin_m;
        IF boundary_margin_m >= greatest(100.0, p_accuracy_m * 0.10) THEN
          verified_level := 'lga';
        END IF;
      END IF;
    END IF;
  END IF;

  IF verified_level = 'none' AND length(trim(coalesce(p_evidence_note,''))) < 10 THEN
    RETURN jsonb_build_object('success', true, 'automatic_verification', false,
      'manual_explanation_required', true,
      'message', 'Automatic verification was unsuccessful. A brief explanation is required for manual review.');
  END IF;

  evidence_value := CASE WHEN verified_level <> 'none'
    THEN coalesce(nullif(trim(p_evidence_note), ''), 'Automatically verified by GPS; no manual explanation required.')
    ELSE trim(p_evidence_note) END;

  INSERT INTO public.locality_verification_requests(
    user_id, state, lga, community, evidence_note, status, latitude, longitude, accuracy_m,
    location_captured_at, matched_ward_objectid, reviewed_at
  ) VALUES (
    auth.uid(), prof.state, prof.lga, prof.community, evidence_value,
    CASE WHEN verified_level <> 'none' THEN 'approved' ELSE 'pending' END,
    p_latitude, p_longitude, p_accuracy_m, p_location_captured_at,
    CASE WHEN ward_record.objectid IS NOT NULL THEN ward_record.objectid ELSE NULL END,
    CASE WHEN verified_level <> 'none' THEN now() ELSE NULL END
  )
  ON CONFLICT (user_id) WHERE status = 'pending'
  DO UPDATE SET state = EXCLUDED.state, lga = EXCLUDED.lga, community = EXCLUDED.community,
    evidence_note = EXCLUDED.evidence_note, latitude = EXCLUDED.latitude, longitude = EXCLUDED.longitude,
    accuracy_m = EXCLUDED.accuracy_m, location_captured_at = EXCLUDED.location_captured_at,
    matched_ward_objectid = EXCLUDED.matched_ward_objectid, status = EXCLUDED.status,
    reviewed_at = EXCLUDED.reviewed_at,
    review_note = CASE WHEN verified_level = 'community'
      THEN 'Automatically verified: GPS accurately matched the declared ward.'
      WHEN verified_level = 'lga'
      THEN 'Automatically verified at LGA level: GPS point is inside the declared LGA and safely away from its boundary; ward not established.'
      ELSE NULL END
  RETURNING id INTO request_id;

  IF verified_level <> 'none' THEN
    UPDATE public.profiles SET locality_verified = true,
      locality_verification_level = verified_level, updated_at = now()
    WHERE id = auth.uid();
  END IF;

  UPDATE public.locality_verification_requests
  SET location_result = CASE WHEN verified_level = 'community' THEN 'community_verified'
      WHEN verified_level = 'lga' THEN 'lga_verified'
      WHEN ward_record.objectid IS NOT NULL THEN 'ward_mismatch_or_low_accuracy' ELSE 'manual_review' END,
      verification_method = CASE WHEN verified_level = 'community' THEN 'gps_ward_boundary'
      WHEN verified_level = 'lga' THEN 'gps_lga_point_with_boundary_margin' ELSE 'manual' END
  WHERE id = request_id;

  INSERT INTO public.audit_logs(actor_id, action, entity_type, entity_id, details)
  VALUES (auth.uid(), CASE WHEN verified_level = 'community' THEN 'locality_auto_verified_community'
      WHEN verified_level = 'lga' THEN 'locality_auto_verified_lga' ELSE 'locality_manual_review_required' END,
    'locality_verification_request', request_id,
    jsonb_build_object('verification_level', verified_level,
      'matched_ward_objectid', ward_record.objectid, 'accuracy_m', p_accuracy_m,
      'lga_boundary_margin_m', boundary_margin_m, 'automatic_match', verified_level <> 'none'));

  RETURN jsonb_build_object('success', true, 'automatic_verification', verified_level <> 'none',
    'manual_explanation_required', false, 'verification_level', verified_level,
    'message', CASE WHEN verified_level = 'community'
      THEN 'Your community locality has been automatically verified.'
      WHEN verified_level = 'lga'
      THEN 'Your LGA has been automatically verified. Community-level voting remains unavailable until your ward is verified.'
      ELSE 'Your request has been sent for manual locality review.' END);
END;
$function$;
