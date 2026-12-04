CREATE OR REPLACE FUNCTION public.submit_govrep_application(p_whatsapp text,p_state text,p_government_body text,p_designation text,p_official_email text,p_document_paths text[],p_explanation text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_profile public.profiles%ROWTYPE; v_id uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to apply.'; END IF;
 SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid();
 IF NOT FOUND OR NOT v_profile.locality_verified THEN RAISE EXCEPTION 'Only locality-verified users may apply.'; END IF;
 IF v_profile.role='govrep' THEN RAISE EXCEPTION 'Your account is already approved as a government representative.'; END IF;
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
CREATE OR REPLACE FUNCTION public.validate_need_geography()
RETURNS trigger LANGUAGE plpgsql SET search_path=''
AS $fn$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.nigeria_lga_boundaries b WHERE lower(trim(b.state_name))=lower(trim(NEW.state)) AND lower(trim(b.lga_name))=lower(trim(NEW.lga))) THEN
  RAISE EXCEPTION 'Select an LGA that belongs to the selected state.';
 END IF;
 IF NULLIF(trim(coalesce(NEW.community,'')),'') IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM public.nigeria_ward_boundaries w WHERE lower(trim(w.state))=lower(trim(NEW.state)) AND lower(trim(w.lga))=lower(trim(NEW.lga)) AND lower(trim(w.ward))=lower(trim(NEW.community))
 ) THEN RAISE EXCEPTION 'Select a ward/community that belongs to the selected LGA, or leave it blank for an LGA-wide report.'; END IF;
 NEW.community:=NULLIF(trim(coalesce(NEW.community,'')),''); RETURN NEW;
END;$fn$;
DROP TRIGGER IF EXISTS validate_need_geography_before_write ON public.needs;
CREATE TRIGGER validate_need_geography_before_write BEFORE INSERT OR UPDATE OF state,lga,community ON public.needs FOR EACH ROW EXECUTE FUNCTION public.validate_need_geography();
