ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS locality_verification_level text NOT NULL DEFAULT 'none';
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_locality_verification_level_check;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_locality_verification_level_check CHECK (locality_verification_level IN ('none','community','lga'));
UPDATE public.profiles SET locality_verification_level=CASE WHEN locality_verified THEN 'community' ELSE 'none' END WHERE locality_verification_level='none';

CREATE OR REPLACE FUNCTION public.reset_locality_verification_on_profile_change()
RETURNS trigger LANGUAGE plpgsql SET search_path='public' AS $$
BEGIN
 IF lower(trim(coalesce(NEW.state,''))) IS DISTINCT FROM lower(trim(coalesce(OLD.state,'')))
 OR lower(trim(coalesce(NEW.lga,''))) IS DISTINCT FROM lower(trim(coalesce(OLD.lga,'')))
 OR lower(trim(coalesce(NEW.community,''))) IS DISTINCT FROM lower(trim(coalesce(OLD.community,''))) THEN
  NEW.locality_verified:=false; NEW.locality_verification_level:='none';
 END IF;
 RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS reset_locality_verification_on_profile_change ON public.profiles;
CREATE TRIGGER reset_locality_verification_on_profile_change BEFORE UPDATE OF state,lga,community ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.reset_locality_verification_on_profile_change();

-- The deployed RPC also contains the LGA fallback, manual-review updates, and audit logging.
-- Its final deployed definition is preserved in the next migration snapshot.
CREATE OR REPLACE FUNCTION public.cast_poll_vote(p_poll_id uuid,p_candidate_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='public' AS $$
DECLARE v_profile public.profiles%ROWTYPE; v_poll public.voting_polls%ROWTYPE; v_gender text;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in before voting.'; END IF;
 SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid() FOR SHARE;
 IF NOT FOUND OR NOT v_profile.locality_verified OR v_profile.locality_verification_level='none' THEN RAISE EXCEPTION 'Only users with verified localities can vote.'; END IF;
 SELECT gender INTO v_gender FROM public.profile_demographics WHERE user_id=auth.uid();
 SELECT * INTO v_poll FROM public.voting_polls WHERE id=p_poll_id AND status='published' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'This poll is not available.'; END IF;
 IF now()<v_poll.starts_at THEN RAISE EXCEPTION 'Voting has not opened yet.'; END IF;
 IF now()>=v_poll.ends_at THEN RAISE EXCEPTION 'Voting has closed.'; END IF;
 IF v_poll.geographic_scope='state' AND lower(trim(v_profile.state))<>lower(trim(v_poll.state)) THEN RAISE EXCEPTION 'This poll is restricted to verified residents of the selected state.';
 ELSIF v_poll.geographic_scope='lga' AND (lower(trim(v_profile.state))<>lower(trim(v_poll.state)) OR lower(trim(v_profile.lga))<>lower(trim(v_poll.lga))) THEN RAISE EXCEPTION 'This poll is restricted to verified residents of the selected LGA.';
 ELSIF v_poll.geographic_scope='community' AND (v_profile.locality_verification_level<>'community' OR lower(trim(v_profile.state))<>lower(trim(v_poll.state)) OR lower(trim(v_profile.lga))<>lower(trim(v_poll.lga)) OR lower(trim(v_profile.community))<>lower(trim(v_poll.community))) THEN RAISE EXCEPTION 'Community polls require community-level verification in the selected community.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.voting_candidates c WHERE c.id=p_candidate_id AND c.poll_id=p_poll_id) THEN RAISE EXCEPTION 'Select a valid candidate or option for this poll.'; END IF;
 INSERT INTO public.voting_ballots(poll_id,candidate_id,user_id,gender_snapshot,state_snapshot,lga_snapshot,community_snapshot) VALUES(p_poll_id,p_candidate_id,auth.uid(),v_gender,v_profile.state,v_profile.lga,v_profile.community);
 RETURN jsonb_build_object('success',true,'message','Your vote has been recorded.');
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'You have already voted in this poll. Each verified account may cast one ballot.';
END; $$;

CREATE OR REPLACE FUNCTION public.delete_need_admin(p_need_id uuid,p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='public' AS $$
DECLARE v_need public.needs%ROWTYPE;
BEGIN
 IF NOT public.is_admin() THEN RAISE EXCEPTION 'Administrator access required.'; END IF;
 SELECT * INTO v_need FROM public.needs WHERE id=p_need_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Report not found or already deleted.'; END IF;
 IF EXISTS(SELECT 1 FROM public.interventions WHERE need_id=p_need_id) OR EXISTS(SELECT 1 FROM public.referrals WHERE need_id=p_need_id) THEN RAISE EXCEPTION 'This report has linked interventions or government referrals. Close or detach those records before deleting the report.'; END IF;
 INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details) VALUES(auth.uid(),'admin_deleted_report','need',p_need_id,jsonb_build_object('title',v_need.title,'state',v_need.state,'lga',v_need.lga,'reason',nullif(trim(coalesce(p_reason,'')),'')));
 DELETE FROM public.needs WHERE id=p_need_id;
 RETURN jsonb_build_object('success',true,'message','Report and its dependent votes, challenges and milestones were deleted.');
END; $$;

CREATE OR REPLACE FUNCTION public.delete_voting_poll_admin(p_poll_id uuid,p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='public' AS $$
DECLARE v_poll public.voting_polls%ROWTYPE; ballot_count integer;
BEGIN
 IF NOT public.is_admin() THEN RAISE EXCEPTION 'Administrator access required.'; END IF;
 SELECT * INTO v_poll FROM public.voting_polls WHERE id=p_poll_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Voting poll not found or already deleted.'; END IF;
 SELECT count(*) INTO ballot_count FROM public.voting_ballots WHERE poll_id=p_poll_id;
 INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details) VALUES(auth.uid(),'admin_deleted_voting_poll','voting_poll',p_poll_id,jsonb_build_object('title',v_poll.title,'status',v_poll.status,'ballots_removed',ballot_count,'reason',nullif(trim(coalesce(p_reason,'')),'')));
 DELETE FROM public.voting_ballots WHERE poll_id=p_poll_id; DELETE FROM public.voting_candidates WHERE poll_id=p_poll_id; DELETE FROM public.voting_polls WHERE id=p_poll_id;
 RETURN jsonb_build_object('success',true,'message','Voting process and its ballots and options were permanently deleted. The deletion was recorded in the audit log.');
END; $$;

REVOKE ALL ON FUNCTION public.reset_locality_verification_on_profile_change() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.delete_need_admin(uuid,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.delete_voting_poll_admin(uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_need_admin(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delete_voting_poll_admin(uuid,text) TO authenticated;
