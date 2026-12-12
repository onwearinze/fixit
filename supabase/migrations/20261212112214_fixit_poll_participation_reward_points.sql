-- Two immediately-qualified points for each successful voting ballot.
CREATE OR REPLACE FUNCTION public.cast_poll_vote(p_poll_id uuid, p_candidate_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $function$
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
 INSERT INTO public.community_points_ledger(user_id,points,event_type,idempotency_key,details) VALUES(auth.uid(),2,'poll_vote','poll-vote:'||p_poll_id::text||':'||auth.uid()::text,jsonb_build_object('poll_id',p_poll_id,'qualification','automatic','reason','cast_poll_ballot')) ON CONFLICT(idempotency_key) DO NOTHING;
 RETURN jsonb_build_object('success',true,'message','Your vote has been recorded. 2 automatically qualified reward points have been added.');
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'You have already voted in this poll. Each verified account may cast one ballot.';
END; $function$;
REVOKE ALL ON FUNCTION public.cast_poll_vote(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.cast_poll_vote(uuid,uuid) TO authenticated;
