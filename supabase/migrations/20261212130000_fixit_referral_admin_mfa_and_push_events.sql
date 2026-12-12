-- FixIt 9ja: qualify referrals based on current verified state, enforce AAL2
-- for administrator database mutations, and keep the behavior path-independent.

CREATE OR REPLACE FUNCTION public.fixit_qualify_referral_for_user(p_referred_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_profile public.profiles%ROWTYPE;
  v_referral public.fixit_referrals%ROWTYPE;
  v_changed integer;
BEGIN
  SELECT * INTO v_profile FROM public.profiles WHERE id = p_referred_user_id;
  IF NOT FOUND OR v_profile.locality_verified IS DISTINCT FROM TRUE
     OR COALESCE(v_profile.locality_verification_level,'') NOT IN ('lga','community') THEN
    RETURN;
  END IF;

  SELECT * INTO v_referral
  FROM public.fixit_referrals
  WHERE referred_user_id = p_referred_user_id AND status = 'pending'
  ORDER BY created_at
  LIMIT 1
  FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;

  UPDATE public.fixit_referrals
  SET status='qualified', points_awarded=3, qualified_at=COALESCE(qualified_at,now())
  WHERE id=v_referral.id AND status='pending';
  GET DIAGNOSTICS v_changed = ROW_COUNT;
  IF v_changed = 0 THEN RETURN; END IF;

  INSERT INTO public.community_points_ledger
    (user_id,points,event_type,related_user_id,idempotency_key,details)
  VALUES
    (v_referral.referrer_id,3,'referral_qualified',p_referred_user_id,
     'referral-qualified:'||v_referral.id::text,
     jsonb_build_object('referral_id',v_referral.id,'referral_code',v_referral.referral_code,
       'qualification_level',v_profile.locality_verification_level,'qualification_source','current_verified_state','permanent',true))
  ON CONFLICT(idempotency_key) DO NOTHING;

  INSERT INTO public.community_notifications(user_id,kind,title,message)
  VALUES(v_referral.referrer_id,'referral_qualified','Referral qualified',
    'A friend you invited is locality-verified. 3 qualified reward points have been added to your account.');
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_qualify_referral_for_user(uuid) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.fixit_qualify_referral_profile_trigger()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
  PERFORM public.fixit_qualify_referral_for_user(NEW.id);
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_qualify_referral_profile_trigger() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS fixit_qualify_referral_on_locality ON public.profiles;
CREATE TRIGGER fixit_qualify_referral_on_locality
AFTER INSERT OR UPDATE ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.fixit_qualify_referral_profile_trigger();

CREATE OR REPLACE FUNCTION public.fixit_qualify_referral_insert_trigger()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
  PERFORM public.fixit_qualify_referral_for_user(NEW.referred_user_id);
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_qualify_referral_insert_trigger() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS fixit_qualify_referral_on_referral_insert ON public.fixit_referrals;
CREATE TRIGGER fixit_qualify_referral_on_referral_insert
AFTER INSERT ON public.fixit_referrals
FOR EACH ROW EXECUTE FUNCTION public.fixit_qualify_referral_insert_trigger();

-- Backfill pending referrals whose referred accounts are already verified.
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT DISTINCT referred_user_id FROM public.fixit_referrals WHERE status='pending' AND referred_user_id IS NOT NULL LOOP
    PERFORM public.fixit_qualify_referral_for_user(r.referred_user_id);
  END LOOP;
END;
$$;

-- AAL2 is an account-level database requirement for any mutation made by an
-- administrator. This applies even when a write originates from an RPC.
CREATE OR REPLACE FUNCTION public.fixit_require_admin_aal2_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path=public
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND public.is_admin()
     AND COALESCE(auth.jwt()->>'aal','aal1') <> 'aal2' THEN
    RAISE EXCEPTION 'Administrator authenticator verification (AAL2) is required before saving changes.'
      USING ERRCODE='42501';
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_require_admin_aal2_write() FROM PUBLIC,anon,authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'profiles','needs','voting_polls','voting_candidates','site_content',
    'fixit_feature_flags','fixit_referrals','community_points_ledger','community_notifications',
    'fixit_admin_audit_log','govrep_applications','govrep_claims',
    'volunteer_applications','donation_methods','fixit_impact_projects',
    'fixit_impact_updates','need_milestones','need_milestone_updates',
    'locality_verification_requests'
  ] LOOP
    IF to_regclass('public.'||t) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS fixit_admin_aal2_write_guard ON public.%I',t);
      EXECUTE format('CREATE TRIGGER fixit_admin_aal2_write_guard BEFORE INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.fixit_require_admin_aal2_write()',t);
    END IF;
  END LOOP;
END;
$$;
