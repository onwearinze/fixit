CREATE OR REPLACE FUNCTION public.validate_profile_geography()
RETURNS trigger LANGUAGE plpgsql SET search_path=''
AS $fn$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.nigeria_lga_boundaries b WHERE lower(trim(b.state_name))=lower(trim(NEW.state)) AND lower(trim(b.lga_name))=lower(trim(NEW.lga))) THEN RAISE EXCEPTION 'Select an LGA that belongs to the selected state.'; END IF;
 IF NULLIF(trim(coalesce(NEW.community,'')),'') IS NULL OR NOT EXISTS(
  SELECT 1 FROM public.nigeria_ward_boundaries w WHERE lower(trim(w.state))=lower(trim(NEW.state)) AND lower(trim(w.lga))=lower(trim(NEW.lga)) AND lower(trim(w.ward))=lower(trim(NEW.community))
 ) THEN RAISE EXCEPTION 'Select a ward/community that belongs to the selected LGA.'; END IF;
 RETURN NEW;
END;$fn$;
DROP TRIGGER IF EXISTS validate_profile_geography_before_write ON public.profiles;
CREATE TRIGGER validate_profile_geography_before_write BEFORE INSERT OR UPDATE OF state,lga,community ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.validate_profile_geography();
CREATE OR REPLACE FUNCTION public.audit_need_milestone_changes()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_id uuid; v_action text; v_details jsonb;
BEGIN
 IF TG_OP='DELETE' THEN v_id:=OLD.id;v_action:='need_milestone_deleted';v_details:=jsonb_build_object('need_id',OLD.need_id,'title',OLD.title);
 ELSE v_id:=NEW.id;v_action:=CASE WHEN TG_OP='INSERT' THEN 'need_milestone_created' ELSE 'need_milestone_updated' END;v_details:=jsonb_build_object('need_id',NEW.need_id,'title',NEW.title,'status',NEW.status); END IF;
 INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details) VALUES(auth.uid(),v_action,'need_milestone',v_id,v_details);
 IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW;
END;$fn$;
DROP TRIGGER IF EXISTS audit_need_milestone_changes ON public.need_milestones;
CREATE TRIGGER audit_need_milestone_changes AFTER INSERT OR UPDATE OR DELETE ON public.need_milestones FOR EACH ROW EXECUTE FUNCTION public.audit_need_milestone_changes();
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
  'states',COALESCE((SELECT jsonb_object_agg(x.state_name,x.vote_count) FROM (SELECT state_snapshot state_name,count(*) vote_count FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY state_snapshot HAVING count(*)>=5) x),'{}'::jsonb),
  'lgas',COALESCE((SELECT jsonb_object_agg(x.lga_name,x.vote_count) FROM (SELECT lga_snapshot lga_name,count(*) vote_count FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY lga_snapshot HAVING count(*)>=5) x),'{}'::jsonb)
 ) ORDER BY c.ballot_number) FROM public.voting_candidates c WHERE c.poll_id=p_poll_id),'[]'::jsonb)) INTO v_results;
 RETURN v_results;
END;$fn$;
REVOKE ALL ON FUNCTION public.get_poll_results(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_poll_results(uuid) TO authenticated;
