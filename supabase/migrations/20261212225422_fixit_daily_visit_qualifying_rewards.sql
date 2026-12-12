-- Daily opening reward: one five-point qualifying reward per user per
-- Africa/Lagos calendar day. The unique ledger key makes retries safe.
CREATE OR REPLACE FUNCTION public.claim_daily_visit_points()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_day date := (now() AT TIME ZONE 'Africa/Lagos')::date;
  v_key text;
  v_inserted integer;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Sign in to receive your daily FixIt participation reward.';
  END IF;

  v_key := 'daily-visit:' || v_user::text || ':' || v_day::text;
  INSERT INTO public.community_points_ledger
    (user_id, points, event_type, idempotency_key, details)
  VALUES
    (v_user, 5, 'daily_visit', v_key,
     jsonb_build_object('qualification','automatic','reason','daily_site_visit','local_date',v_day,'timezone','Africa/Lagos'))
  ON CONFLICT (idempotency_key) DO NOTHING;

  GET DIAGNOSTICS v_inserted = ROW_COUNT;
  RETURN jsonb_build_object(
    'success', true,
    'awarded', v_inserted = 1,
    'points', CASE WHEN v_inserted = 1 THEN 5 ELSE 0 END,
    'local_date', v_day,
    'message', CASE WHEN v_inserted = 1
      THEN 'You earned 5 qualifying FixIt points for today. Thank you for showing up!'
      ELSE 'Your daily FixIt points have already been claimed today.' END
  );
END;
$$;
REVOKE ALL ON FUNCTION public.claim_daily_visit_points() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_daily_visit_points() TO authenticated;

-- Daily visit rewards and poll participation rewards are both qualifying
-- points. Poll voting already inserts a two-point poll_vote ledger event in
-- cast_poll_vote; include both event types in the qualifying balance.
CREATE OR REPLACE FUNCTION public.fixit_user_qualifying_points(p_user_id uuid)
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  WITH lots AS (
    SELECT l.report_id,
      CASE
        WHEN coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' THEN 'support_given'
        WHEN coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' THEN 'challenge_submitted'
        ELSE coalesce(l.details->>'origin_event_type',l.event_type)
      END AS origin_event_type,
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) AS origin_user_id,
      sum(l.points)::bigint AS amount
    FROM public.community_points_ledger l
    WHERE l.user_id=p_user_id AND l.report_id IS NOT NULL
    GROUP BY l.report_id,
      CASE
        WHEN coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' THEN 'support_given'
        WHEN coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' THEN 'challenge_submitted'
        ELSE coalesce(l.details->>'origin_event_type',l.event_type)
      END,
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
  ), report_points AS (
    SELECT greatest(coalesce(sum(CASE
      WHEN n.status::text IN ('verified','verified_qualified') THEN lots.amount
      WHEN n.status::text='rejected' AND lots.origin_event_type='challenge_submitted'
        AND EXISTS (SELECT 1 FROM public.need_votes v
          WHERE v.need_id=n.id AND v.user_id=lots.origin_user_id AND v.vote::text='challenge')
        THEN lots.amount
      ELSE 0 END),0)::bigint,0) AS amount
    FROM lots JOIN public.needs n ON n.id=lots.report_id
  ), other_qualified AS (
    SELECT coalesce(sum(points),0)::bigint AS amount
    FROM public.community_points_ledger
    WHERE user_id=p_user_id
      AND event_type IN ('referral_qualified','referral_revoked','poll_vote','daily_visit')
  )
  SELECT (SELECT amount FROM report_points)+(SELECT amount FROM other_qualified);
$$;
REVOKE ALL ON FUNCTION public.fixit_user_qualifying_points(uuid) FROM PUBLIC, anon, authenticated;


-- Poll participation reward: award two qualifying points only after a ballot
-- is successfully inserted. The unique ledger key prevents duplicate awards.
CREATE OR REPLACE FUNCTION public.cast_poll_vote(p_poll_id uuid, p_candidate_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_profile public.profiles%ROWTYPE;
  v_poll public.voting_polls%ROWTYPE;
  v_gender text;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in before voting.'; END IF;
  SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid() FOR SHARE;
  IF NOT FOUND OR NOT v_profile.locality_verified OR v_profile.locality_verification_level='none' THEN
    RAISE EXCEPTION 'Only users with verified localities can vote.';
  END IF;
  SELECT gender INTO v_gender FROM public.profile_demographics WHERE user_id=auth.uid();
  SELECT * INTO v_poll FROM public.voting_polls WHERE id=p_poll_id AND status='published' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'This poll is not available.'; END IF;
  IF now()<v_poll.starts_at THEN RAISE EXCEPTION 'Voting has not opened yet.'; END IF;
  IF now()>=v_poll.ends_at THEN RAISE EXCEPTION 'Voting has closed.'; END IF;

  IF v_poll.geographic_scope='state'
     AND lower(trim(v_profile.state))<>lower(trim(v_poll.state)) THEN
    RAISE EXCEPTION 'This poll is restricted to verified residents of the selected state.';
  ELSIF v_poll.geographic_scope='lga'
     AND (lower(trim(v_profile.state))<>lower(trim(v_poll.state))
       OR lower(trim(v_profile.lga))<>lower(trim(v_poll.lga))) THEN
    RAISE EXCEPTION 'This poll is restricted to verified residents of the selected LGA.';
  ELSIF v_poll.geographic_scope='community'
     AND (v_profile.locality_verification_level<>'community'
       OR lower(trim(v_profile.state))<>lower(trim(v_poll.state))
       OR lower(trim(v_profile.lga))<>lower(trim(v_poll.lga))
       OR lower(trim(v_profile.community))<>lower(trim(v_poll.community))) THEN
    RAISE EXCEPTION 'Community polls require community-level verification in the selected community.';
  END IF;

  IF NOT EXISTS(SELECT 1 FROM public.voting_candidates c WHERE c.id=p_candidate_id AND c.poll_id=p_poll_id) THEN
    RAISE EXCEPTION 'Select a valid candidate or option for this poll.';
  END IF;

  INSERT INTO public.voting_ballots(poll_id,candidate_id,user_id,gender_snapshot,state_snapshot,lga_snapshot,community_snapshot)
  VALUES(p_poll_id,p_candidate_id,auth.uid(),v_gender,v_profile.state,v_profile.lga,v_profile.community);

  INSERT INTO public.community_points_ledger(user_id,points,event_type,idempotency_key,details)
  VALUES(auth.uid(),2,'poll_vote','poll-vote:'||p_poll_id::text||':'||auth.uid()::text,
    jsonb_build_object('poll_id',p_poll_id,'qualification','automatic','reason','cast_poll_ballot'))
  ON CONFLICT(idempotency_key) DO NOTHING;

  RETURN jsonb_build_object('success',true,'message','Your vote has been recorded. 2 automatically qualified reward points have been added.');
EXCEPTION WHEN unique_violation THEN
  RAISE EXCEPTION 'You have already voted in this poll. Each verified account may cast one ballot.';
END;
$$;
REVOKE ALL ON FUNCTION public.cast_poll_vote(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cast_poll_vote(uuid,uuid) TO authenticated;
