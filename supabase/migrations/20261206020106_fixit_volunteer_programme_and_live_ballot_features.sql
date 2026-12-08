ALTER TABLE public.voting_candidates
  ADD COLUMN IF NOT EXISTS party_logo_url text;

CREATE TABLE IF NOT EXISTS public.volunteer_applications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  state text NOT NULL,
  lga text NOT NULL,
  motivation text NOT NULL CHECK (length(trim(motivation)) BETWEEN 30 AND 1500),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','approved','rejected','revoked','withdrawn')),
  reviewed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, state, lga)
);
CREATE INDEX IF NOT EXISTS volunteer_applications_lga_status_idx
  ON public.volunteer_applications (lower(state), lower(lga), status);
CREATE INDEX IF NOT EXISTS volunteer_applications_queue_idx
  ON public.volunteer_applications (status, created_at);

ALTER TABLE public.volunteer_applications ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "volunteer applicants read own" ON public.volunteer_applications;
CREATE POLICY "volunteer applicants read own"
  ON public.volunteer_applications FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()) OR public.is_admin());
REVOKE ALL ON public.volunteer_applications FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.volunteer_applications TO authenticated;

CREATE OR REPLACE FUNCTION public.submit_volunteer_application(p_motivation text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_profile public.profiles%ROWTYPE; v_count integer; v_existing public.volunteer_applications%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to apply.'; END IF;
  SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid() FOR UPDATE;
  IF NOT FOUND OR NOT v_profile.locality_verified OR v_profile.locality_verification_level NOT IN ('lga','community') THEN
    RAISE EXCEPTION 'A verified LGA or community locality is required.';
  END IF;
  IF length(trim(COALESCE(p_motivation,''))) NOT BETWEEN 30 AND 1500 THEN
    RAISE EXCEPTION 'Explain why you want to volunteer in at least 30 characters.';
  END IF;
  SELECT * INTO v_existing FROM public.volunteer_applications
  WHERE user_id=auth.uid() AND lower(state)=lower(v_profile.state) AND lower(lga)=lower(v_profile.lga);
  IF FOUND THEN
    IF v_existing.status='pending' THEN RAISE EXCEPTION 'Your volunteer application is already under review.'; END IF;
    IF v_existing.status='approved' THEN RAISE EXCEPTION 'You are already an approved volunteer for this LGA.'; END IF;
    IF v_existing.status='rejected' THEN RAISE EXCEPTION 'Your application was rejected. A second application for this LGA is not permitted.'; END IF;
    RAISE EXCEPTION 'A previous application exists for this LGA. Contact FixIt support if your circumstances have changed.';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(lower(v_profile.state)||'|'||lower(v_profile.lga),0));
  SELECT count(*) INTO v_count FROM public.volunteer_applications
  WHERE lower(state)=lower(v_profile.state) AND lower(lga)=lower(v_profile.lga) AND status='approved';
  IF v_count >= 5 THEN RAISE EXCEPTION 'The volunteer quota for your LGA has been filled.'; END IF;
  INSERT INTO public.volunteer_applications(user_id,state,lga,motivation)
  VALUES(auth.uid(),v_profile.state,v_profile.lga,trim(p_motivation));
  RETURN jsonb_build_object('success',true,'message','Your volunteer application has been submitted for review.');
END;
$$;
REVOKE ALL ON FUNCTION public.submit_volunteer_application(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_volunteer_application(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.review_volunteer_application(
  p_application_id uuid, p_decision text, p_note text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_app public.volunteer_applications%ROWTYPE; v_count integer;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'Administrator access required.'; END IF;
  IF p_decision NOT IN ('approved','rejected','revoked') THEN RAISE EXCEPTION 'Invalid volunteer decision.'; END IF;
  SELECT * INTO v_app FROM public.volunteer_applications WHERE id=p_application_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Volunteer application not found.'; END IF;
  IF p_decision='approved' THEN
    IF v_app.status<>'pending' THEN RAISE EXCEPTION 'Only pending applications can be approved.'; END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(lower(v_app.state)||'|'||lower(v_app.lga),0));
    SELECT count(*) INTO v_count FROM public.volunteer_applications
    WHERE lower(state)=lower(v_app.state) AND lower(lga)=lower(v_app.lga) AND status='approved';
    IF v_count >= 5 THEN RAISE EXCEPTION 'The five-volunteer quota for this LGA has been filled.'; END IF;
    UPDATE public.profiles SET role='volunteer'::public.fixit_role, updated_at=now()
    WHERE id=v_app.user_id AND role='user'::public.fixit_role;
    IF NOT FOUND THEN RAISE EXCEPTION 'Applicant no longer has an eligible citizen account.'; END IF;
  ELSIF p_decision='rejected' AND v_app.status<>'pending' THEN
    RAISE EXCEPTION 'Only pending applications can be rejected.';
  ELSIF p_decision='revoked' AND v_app.status<>'approved' THEN
    RAISE EXCEPTION 'Only an approved volunteer can be revoked.';
  END IF;
  UPDATE public.volunteer_applications
  SET status=p_decision, reviewed_by=auth.uid(), reviewed_at=now(),
      review_note=NULLIF(trim(COALESCE(p_note,'')),''), updated_at=now()
  WHERE id=p_application_id;
  IF p_decision='revoked' THEN
    UPDATE public.profiles SET role='user'::public.fixit_role, updated_at=now()
    WHERE id=v_app.user_id AND role='volunteer'::public.fixit_role;
  END IF;
  RETURN jsonb_build_object('success',true,'message',
    CASE p_decision WHEN 'approved' THEN 'Volunteer approved.' WHEN 'rejected' THEN 'Application rejected. The applicant cannot reapply for this LGA.' ELSE 'Volunteer access revoked. The LGA position is available again.' END);
END;
$$;
REVOKE ALL ON FUNCTION public.review_volunteer_application(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_volunteer_application(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_poll_ballot(p_poll_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_profile public.profiles%ROWTYPE; v_poll public.voting_polls%ROWTYPE;
        v_has_voted boolean; v_candidates jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to view your ballot.'; END IF;
  SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid();
  IF NOT FOUND OR NOT v_profile.locality_verified THEN RAISE EXCEPTION 'Verified locality required.'; END IF;
  SELECT * INTO v_poll FROM public.voting_polls WHERE id=p_poll_id AND status='published';
  IF NOT FOUND THEN RAISE EXCEPTION 'Poll not found.'; END IF;
  IF v_poll.geographic_scope='state' AND lower(trim(v_profile.state))<>lower(trim(v_poll.state)) THEN
    RAISE EXCEPTION 'This poll is restricted to the selected state.';
  ELSIF v_poll.geographic_scope='lga' AND (lower(trim(v_profile.state))<>lower(trim(v_poll.state)) OR lower(trim(v_profile.lga))<>lower(trim(v_poll.lga))) THEN
    RAISE EXCEPTION 'This poll is restricted to the selected LGA.';
  ELSIF v_poll.geographic_scope='community' AND (v_profile.locality_verification_level<>'community' OR lower(trim(v_profile.state))<>lower(trim(v_poll.state)) OR lower(trim(v_profile.lga))<>lower(trim(v_poll.lga)) OR lower(trim(v_profile.community))<>lower(trim(v_poll.community))) THEN
    RAISE EXCEPTION 'This poll is restricted to the selected community.';
  END IF;
  v_has_voted := public.has_voted_in_poll(p_poll_id);
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id',c.id,'poll_id',c.poll_id,'candidate_name',c.candidate_name,
    'party_name',c.party_name,'party_logo_url',c.party_logo_url,'ballot_number',c.ballot_number
  ) ORDER BY
    CASE WHEN v_has_voted THEN COALESCE(v.votes,0) END DESC NULLS LAST,
    CASE WHEN NOT v_has_voted THEN md5(auth.uid()::text||c.id::text) END
  ),'[]'::jsonb) INTO v_candidates
  FROM public.voting_candidates c
  LEFT JOIN (SELECT candidate_id,count(*)::bigint votes FROM public.voting_ballots WHERE poll_id=p_poll_id GROUP BY candidate_id) v
    ON v.candidate_id=c.id
  WHERE c.poll_id=p_poll_id;
  RETURN jsonb_build_object('has_voted',v_has_voted,'candidates',v_candidates);
END;
$$;
REVOKE ALL ON FUNCTION public.get_poll_ballot(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_poll_ballot(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_poll_results(p_poll_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_poll public.voting_polls%ROWTYPE; v_results jsonb; v_total bigint;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to view poll results.'; END IF;
  SELECT * INTO v_poll FROM public.voting_polls WHERE id=p_poll_id AND status='published';
  IF NOT FOUND THEN RAISE EXCEPTION 'Poll not found.'; END IF;
  SELECT count(*) INTO v_total FROM public.voting_ballots WHERE poll_id=p_poll_id;
  IF NOT public.is_admin() THEN
    IF NOT public.has_voted_in_poll(p_poll_id) THEN RAISE EXCEPTION 'Cast your ballot before viewing results.'; END IF;
    IF v_total<20 THEN RAISE EXCEPTION 'Results will appear to participants after at least 20 votes have been cast.'; END IF;
  END IF;
  SELECT jsonb_build_object(
    'total_votes',v_total,
    'candidates',COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'candidate_id',c.id,'candidate_name',c.candidate_name,'party_name',c.party_name,
      'party_logo_url',c.party_logo_url,
      'votes',COALESCE((SELECT count(*) FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id),0),
      'gender',COALESCE((SELECT jsonb_object_agg(g.gender_label,g.vote_count) FROM (
        SELECT CASE gender_snapshot WHEN 'male' THEN 'Male' WHEN 'female' THEN 'Female' ELSE 'Prefer not to say / Not provided' END gender_label,count(*) vote_count
        FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY 1 HAVING count(*)>=5) g),'{}'::jsonb),
      'states',COALESCE((SELECT jsonb_object_agg(x.state_name,x.vote_count) FROM (
        SELECT state_snapshot state_name,count(*) vote_count FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY state_snapshot HAVING count(*)>=5) x),'{}'::jsonb),
      'lgas',COALESCE((SELECT jsonb_object_agg(x.lga_name,x.vote_count) FROM (
        SELECT lga_snapshot lga_name,count(*) vote_count FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY lga_snapshot HAVING count(*)>=5) x),'{}'::jsonb)
    ) ORDER BY (SELECT count(*) FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id) DESC,c.candidate_name)
    FROM public.voting_candidates c WHERE c.poll_id=p_poll_id),'[]'::jsonb)
  ) INTO v_results;
  RETURN v_results;
END;
$$;
REVOKE ALL ON FUNCTION public.get_poll_results(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_poll_results(uuid) TO authenticated;

REVOKE ALL ON TABLE public.voting_ballots FROM PUBLIC, anon, authenticated;
GRANT INSERT ON TABLE public.voting_ballots TO authenticated;
