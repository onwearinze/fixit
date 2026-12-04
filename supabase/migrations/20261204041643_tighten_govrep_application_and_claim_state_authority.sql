CREATE OR REPLACE FUNCTION public.submit_govrep_application(p_whatsapp text,p_state text,p_government_body text,p_designation text,p_official_email text,p_document_paths text[],p_explanation text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_profile public.profiles%ROWTYPE; v_id uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to apply.'; END IF;
 SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid();
 IF NOT FOUND OR NOT v_profile.locality_verified THEN RAISE EXCEPTION 'Only locality-verified users may apply.'; END IF;
 IF v_profile.role<>'user' THEN RAISE EXCEPTION 'Only ordinary Concerned Citizen accounts may apply for this role.'; END IF;
 IF lower(trim(v_profile.state))<>lower(trim(p_state)) THEN RAISE EXCEPTION 'Apply from the state in your verified profile.'; END IF;
 IF cardinality(coalesce(p_document_paths,'{}'))>5 THEN RAISE EXCEPTION 'Upload up to five supporting documents.'; END IF;
 IF EXISTS(SELECT 1 FROM unnest(coalesce(p_document_paths,'{}')) p WHERE split_part(p,'/',1)<>auth.uid()::text) THEN RAISE EXCEPTION 'Documents must belong to your account folder.'; END IF;
 INSERT INTO public.govrep_applications(user_id,whatsapp_contact,state,government_body,designation,official_email,supporting_document_paths,explanation)
 VALUES(auth.uid(),p_whatsapp,trim(p_state),trim(p_government_body),trim(p_designation),NULLIF(trim(coalesce(p_official_email,'')),''),coalesce(p_document_paths,'{}'),trim(p_explanation)) RETURNING id INTO v_id;
 RETURN jsonb_build_object('success',true,'application_id',v_id);
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'You already have a pending application.';
END;$fn$;
REVOKE ALL ON FUNCTION public.submit_govrep_application(text,text,text,text,text,text[],text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.submit_govrep_application(text,text,text,text,text,text[],text) TO authenticated;
CREATE OR REPLACE FUNCTION public.submit_govrep_claim(p_need_id uuid,p_claim_status text,p_statement text,p_evidence_paths text[] DEFAULT '{}')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_profile public.profiles%ROWTYPE; v_need public.needs%ROWTYPE; v_id uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to submit a government response.'; END IF;
 SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid();
 IF NOT FOUND OR v_profile.role<>'govrep' THEN RAISE EXCEPTION 'Only approved government representatives can submit responses.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.govrep_applications a WHERE a.user_id=auth.uid() AND a.status='approved' AND lower(trim(a.state))=lower(trim(v_profile.state))) THEN RAISE EXCEPTION 'Your government representative approval is not active for your current state.'; END IF;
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
