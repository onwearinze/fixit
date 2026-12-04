-- FixIt 9ja: government representative accountability, milestones, locality access and voter-only results.
ALTER TABLE public.needs ALTER COLUMN community DROP NOT NULL;
CREATE TABLE IF NOT EXISTS public.govrep_applications (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
 whatsapp_contact text NOT NULL CHECK(length(trim(whatsapp_contact)) BETWEEN 7 AND 30), state text NOT NULL,
 government_body text NOT NULL CHECK(length(trim(government_body)) BETWEEN 2 AND 160),
 designation text NOT NULL CHECK(length(trim(designation)) BETWEEN 2 AND 120), official_email text,
 supporting_document_paths text[] NOT NULL DEFAULT '{}',
 explanation text NOT NULL CHECK(length(trim(explanation)) BETWEEN 30 AND 2000),
 status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','approved','rejected','revoked')),
 reviewed_by uuid REFERENCES public.profiles(id), reviewed_at timestamptz, review_note text,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS govrep_one_pending_application_per_user ON public.govrep_applications(user_id) WHERE status='pending';
CREATE INDEX IF NOT EXISTS govrep_applications_state_status_idx ON public.govrep_applications(state,status,created_at DESC);
ALTER TABLE public.govrep_applications ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS govrep_applicant_read_own ON public.govrep_applications;
CREATE POLICY govrep_applicant_read_own ON public.govrep_applications FOR SELECT TO authenticated USING(user_id=auth.uid() OR public.is_admin());
DROP POLICY IF EXISTS govrep_admin_read_all ON public.govrep_applications;
CREATE POLICY govrep_admin_read_all ON public.govrep_applications FOR SELECT TO authenticated USING(public.is_admin());
REVOKE ALL ON public.govrep_applications FROM anon,authenticated;
GRANT SELECT ON public.govrep_applications TO authenticated;
CREATE TABLE IF NOT EXISTS public.govrep_claims (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), need_id uuid NOT NULL REFERENCES public.needs(id) ON DELETE CASCADE,
 govrep_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
 claim_status text NOT NULL CHECK(claim_status IN ('completed','in_progress','under_review','acknowledged')),
 statement text NOT NULL CHECK(length(trim(statement)) BETWEEN 10 AND 2000),
 evidence_paths text[] NOT NULL DEFAULT '{}', created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS govrep_claims_need_created_idx ON public.govrep_claims(need_id,created_at DESC);
ALTER TABLE public.govrep_claims ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS govrep_claims_public_read ON public.govrep_claims;
CREATE POLICY govrep_claims_public_read ON public.govrep_claims FOR SELECT TO anon,authenticated USING(true);
REVOKE ALL ON public.govrep_claims FROM anon,authenticated;
GRANT SELECT ON public.govrep_claims TO anon,authenticated;
CREATE TABLE IF NOT EXISTS public.govrep_claim_votes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), claim_id uuid NOT NULL REFERENCES public.govrep_claims(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
 vote text NOT NULL CHECK(vote IN ('true','false','no_evidence')), created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(claim_id,user_id)
);
ALTER TABLE public.govrep_claim_votes ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS govrep_claim_votes_own_read ON public.govrep_claim_votes;
CREATE POLICY govrep_claim_votes_own_read ON public.govrep_claim_votes FOR SELECT TO authenticated USING(user_id=auth.uid());
REVOKE ALL ON public.govrep_claim_votes FROM anon,authenticated;
GRANT SELECT ON public.govrep_claim_votes TO authenticated;
CREATE TABLE IF NOT EXISTS public.need_milestones (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), need_id uuid NOT NULL REFERENCES public.needs(id) ON DELETE CASCADE,
 title text NOT NULL CHECK(length(trim(title)) BETWEEN 3 AND 140), description text NOT NULL DEFAULT '' CHECK(length(description)<=2000),
 status text NOT NULL DEFAULT 'planned' CHECK(status IN ('planned','in_progress','completed','blocked')),
 target_date date, completed_at timestamptz, evidence_paths text[] NOT NULL DEFAULT '{}',
 created_by uuid NOT NULL REFERENCES public.profiles(id), updated_by uuid NOT NULL REFERENCES public.profiles(id),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS need_milestones_need_created_idx ON public.need_milestones(need_id,created_at);
ALTER TABLE public.need_milestones ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS need_milestones_public_read ON public.need_milestones;
CREATE POLICY need_milestones_public_read ON public.need_milestones FOR SELECT TO anon,authenticated USING(true);
DROP POLICY IF EXISTS need_milestones_admin_write ON public.need_milestones;
CREATE POLICY need_milestones_admin_write ON public.need_milestones FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
GRANT SELECT ON public.need_milestones TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.need_milestones TO authenticated;
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types) VALUES
 ('govrep-applications','govrep-applications',false,10485760,ARRAY['application/pdf','image/jpeg','image/png','image/webp']),
 ('govrep-claim-evidence','govrep-claim-evidence',true,8388608,ARRAY['image/jpeg','image/png','image/webp','application/pdf']),
 ('report-milestone-evidence','report-milestone-evidence',true,8388608,ARRAY['image/jpeg','image/png','image/webp','application/pdf'])
ON CONFLICT(id) DO NOTHING;
DROP POLICY IF EXISTS govrep_application_docs_upload_own ON storage.objects;
CREATE POLICY govrep_application_docs_upload_own ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='govrep-applications' AND (storage.foldername(name))[1]=auth.uid()::text);
DROP POLICY IF EXISTS govrep_application_docs_read_own_admin ON storage.objects;
CREATE POLICY govrep_application_docs_read_own_admin ON storage.objects FOR SELECT TO authenticated USING(bucket_id='govrep-applications' AND ((storage.foldername(name))[1]=auth.uid()::text OR public.is_admin()));
DROP POLICY IF EXISTS govrep_application_docs_delete_own ON storage.objects;
CREATE POLICY govrep_application_docs_delete_own ON storage.objects FOR DELETE TO authenticated USING(bucket_id='govrep-applications' AND (storage.foldername(name))[1]=auth.uid()::text);
DROP POLICY IF EXISTS govrep_claim_evidence_public_read ON storage.objects;
CREATE POLICY govrep_claim_evidence_public_read ON storage.objects FOR SELECT TO anon,authenticated USING(bucket_id='govrep-claim-evidence');
DROP POLICY IF EXISTS govrep_claim_evidence_upload_govrep ON storage.objects;
CREATE POLICY govrep_claim_evidence_upload_govrep ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='govrep-claim-evidence' AND (storage.foldername(name))[1]=auth.uid()::text AND EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.role='govrep'));
DROP POLICY IF EXISTS milestone_evidence_public_read ON storage.objects;
CREATE POLICY milestone_evidence_public_read ON storage.objects FOR SELECT TO anon,authenticated USING(bucket_id='report-milestone-evidence');
DROP POLICY IF EXISTS milestone_evidence_admin_upload ON storage.objects;
CREATE POLICY milestone_evidence_admin_upload ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='report-milestone-evidence' AND (storage.foldername(name))[1]=auth.uid()::text AND public.is_admin());
CREATE OR REPLACE FUNCTION public.review_govrep_application(p_application_id uuid,p_decision text,p_note text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_app public.govrep_applications%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Only an administrator can review government representative applications.'; END IF;
 IF p_decision NOT IN ('approved','rejected','revoked') THEN RAISE EXCEPTION 'Invalid application decision.'; END IF;
 SELECT * INTO v_app FROM public.govrep_applications WHERE id=p_application_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Application not found.'; END IF;
 IF p_decision='revoked' AND v_app.status<>'approved' THEN RAISE EXCEPTION 'Only an approved representative can be revoked.'; END IF;
 UPDATE public.govrep_applications SET status=p_decision,reviewed_by=auth.uid(),reviewed_at=now(),review_note=NULLIF(trim(coalesce(p_note,'')),''),updated_at=now() WHERE id=p_application_id;
 IF p_decision='approved' THEN UPDATE public.profiles SET role='govrep' WHERE id=v_app.user_id;
 ELSE UPDATE public.profiles SET role='user' WHERE id=v_app.user_id AND role='govrep'; END IF;
 INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details)
 VALUES(auth.uid(),'govrep_application_'||p_decision,'govrep_application',p_application_id,jsonb_build_object('user_id',v_app.user_id,'state',v_app.state,'note',p_note));
 RETURN jsonb_build_object('success',true,'status',p_decision);
END;$fn$;
REVOKE ALL ON FUNCTION public.review_govrep_application(uuid,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.review_govrep_application(uuid,text,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.submit_govrep_claim(p_need_id uuid,p_claim_status text,p_statement text,p_evidence_paths text[] DEFAULT '{}')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_profile public.profiles%ROWTYPE; v_need public.needs%ROWTYPE; v_id uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to submit a government response.'; END IF;
 SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid();
 IF NOT FOUND OR v_profile.role<>'govrep' THEN RAISE EXCEPTION 'Only approved government representatives can submit responses.'; END IF;
 SELECT * INTO v_need FROM public.needs WHERE id=p_need_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Report not found.'; END IF;
 IF lower(trim(v_need.state))<>lower(trim(v_profile.state)) THEN RAISE EXCEPTION 'You may only respond to reports within your approved state.'; END IF;
 IF p_claim_status NOT IN ('completed','in_progress','under_review','acknowledged') THEN RAISE EXCEPTION 'Select a valid government response status.'; END IF;
 IF cardinality(coalesce(p_evidence_paths,'{}'))>5 THEN RAISE EXCEPTION 'A response may include up to five evidence files.'; END IF;
 IF EXISTS(SELECT 1 FROM unnest(coalesce(p_evidence_paths,'{}')) p WHERE split_part(p,'/',1)<>auth.uid()::text) THEN RAISE EXCEPTION 'Evidence must be uploaded to your own folder.'; END IF;
 INSERT INTO public.govrep_claims(need_id,govrep_id,claim_status,statement,evidence_paths) VALUES(p_need_id,auth.uid(),p_claim_status,p_statement,coalesce(p_evidence_paths,'{}')) RETURNING id INTO v_id;
 INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details) VALUES(auth.uid(),'govrep_claim_submitted','govrep_claim',v_id,jsonb_build_object('need_id',p_need_id,'claim_status',p_claim_status));
 RETURN jsonb_build_object('success',true,'claim_id',v_id);
END;$fn$;
REVOKE ALL ON FUNCTION public.submit_govrep_claim(uuid,text,text,text[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.submit_govrep_claim(uuid,text,text,text[]) TO authenticated;
CREATE OR REPLACE FUNCTION public.vote_govrep_claim(p_claim_id uuid,p_vote text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_profile public.profiles%ROWTYPE; v_claim public.govrep_claims%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to assess this government response.'; END IF;
 SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid();
 IF NOT FOUND OR NOT v_profile.locality_verified THEN RAISE EXCEPTION 'Only locality-verified users can assess government responses.'; END IF;
 SELECT * INTO v_claim FROM public.govrep_claims WHERE id=p_claim_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Government response not found.'; END IF;
 IF v_claim.govrep_id=auth.uid() THEN RAISE EXCEPTION 'You cannot assess your own government response.'; END IF;
 IF p_vote NOT IN ('true','false','no_evidence') THEN RAISE EXCEPTION 'Select True, False or No evidence.'; END IF;
 INSERT INTO public.govrep_claim_votes(claim_id,user_id,vote) VALUES(p_claim_id,auth.uid(),p_vote);
 RETURN jsonb_build_object('success',true,'message','Your assessment has been recorded.');
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'You have already assessed this government response.';
END;$fn$;
REVOKE ALL ON FUNCTION public.vote_govrep_claim(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.vote_govrep_claim(uuid,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.get_govrep_claim_vote_summary(p_claim_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_profile public.profiles%ROWTYPE; v_claim public.govrep_claims%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to view claim assessments.'; END IF;
 SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid();
 IF NOT FOUND OR NOT v_profile.locality_verified THEN RAISE EXCEPTION 'Only locality-verified users can view claim assessments.'; END IF;
 SELECT * INTO v_claim FROM public.govrep_claims WHERE id=p_claim_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Government response not found.'; END IF;
 RETURN jsonb_build_object('true',(SELECT count(*) FROM public.govrep_claim_votes WHERE claim_id=p_claim_id AND vote='true'),
 'false',(SELECT count(*) FROM public.govrep_claim_votes WHERE claim_id=p_claim_id AND vote='false'),
 'no_evidence',(SELECT count(*) FROM public.govrep_claim_votes WHERE claim_id=p_claim_id AND vote='no_evidence'),
 'my_vote',(SELECT vote FROM public.govrep_claim_votes WHERE claim_id=p_claim_id AND user_id=auth.uid()));
END;$fn$;
REVOKE ALL ON FUNCTION public.get_govrep_claim_vote_summary(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_govrep_claim_vote_summary(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.get_poll_results(p_poll_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='public'
AS $fn$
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
 SELECT jsonb_build_object('total_votes',v_total,'candidates',COALESCE((SELECT jsonb_agg(jsonb_build_object(
  'candidate_id',c.id,'candidate_name',c.candidate_name,'party_name',c.party_name,
  'votes',(SELECT count(*) FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id),
  'gender',COALESCE((SELECT jsonb_object_agg(g.gender_label,g.vote_count) FROM (SELECT CASE gender_snapshot WHEN 'male' THEN 'Male' WHEN 'female' THEN 'Female' ELSE 'Prefer not to say / Not provided' END gender_label,count(*) vote_count FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY 1 HAVING count(*)>=5) g),'{}'::jsonb),
  'states',COALESCE((SELECT jsonb_object_agg(s.state_name,s.vote_count) FROM (SELECT state_snapshot state_name,count(*) vote_count FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY state_snapshot HAVING count(*)>=5) s),'{}'::jsonb),
  'lgas',COALESCE((SELECT jsonb_object_agg(l.lga_name,l.vote_count) FROM (SELECT lga_snapshot lga_name,count(*) vote_count FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY lga_snapshot HAVING count(*)>=5) l),'{}'::jsonb)
 ) ORDER BY c.ballot_number) FROM public.voting_candidates c WHERE c.poll_id=p_poll_id),'[]'::jsonb)) INTO v_results;
 RETURN v_results;
END;$fn$;
REVOKE ALL ON FUNCTION public.get_poll_results(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_poll_results(uuid) TO authenticated;
CREATE INDEX IF NOT EXISTS needs_location_idx ON public.needs(state,lga,community);
DROP POLICY IF EXISTS public_read_nigeria_state_boundaries ON public.nigeria_state_boundaries;
CREATE POLICY public_read_nigeria_state_boundaries ON public.nigeria_state_boundaries FOR SELECT TO anon,authenticated USING(true);
DROP POLICY IF EXISTS public_read_nigeria_lga_boundaries ON public.nigeria_lga_boundaries;
CREATE POLICY public_read_nigeria_lga_boundaries ON public.nigeria_lga_boundaries FOR SELECT TO anon,authenticated USING(true);
DROP POLICY IF EXISTS public_read_nigeria_ward_boundaries ON public.nigeria_ward_boundaries;
CREATE POLICY public_read_nigeria_ward_boundaries ON public.nigeria_ward_boundaries FOR SELECT TO anon,authenticated USING(true);
GRANT SELECT ON public.nigeria_state_boundaries,public.nigeria_lga_boundaries,public.nigeria_ward_boundaries TO anon,authenticated;
CREATE INDEX IF NOT EXISTS needs_search_idx ON public.needs USING gin(to_tsvector('simple',coalesce(title,'')||' '||coalesce(description,'')||' '||coalesce(state,'')||' '||coalesce(lga,'')||' '||coalesce(community,'')));
CREATE INDEX IF NOT EXISTS voting_polls_search_idx ON public.voting_polls USING gin(to_tsvector('simple',coalesce(title,'')||' '||coalesce(description,'')||' '||coalesce(state,'')||' '||coalesce(lga,'')));
