CREATE OR REPLACE FUNCTION public.validate_profile_geography()
RETURNS trigger LANGUAGE plpgsql SET search_path=''
AS $fn$
BEGIN
 IF TG_OP='UPDATE' AND lower(trim(coalesce(NEW.state,'')))=lower(trim(coalesce(OLD.state,'')))
 AND lower(trim(coalesce(NEW.lga,'')))=lower(trim(coalesce(OLD.lga,'')))
 AND lower(trim(coalesce(NEW.community,'')))=lower(trim(coalesce(OLD.community,''))) THEN RETURN NEW; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.nigeria_lga_boundaries b WHERE lower(trim(b.state_name))=lower(trim(NEW.state)) AND lower(trim(b.lga_name))=lower(trim(NEW.lga))) THEN RAISE EXCEPTION 'Select an LGA that belongs to the selected state.'; END IF;
 IF NULLIF(trim(coalesce(NEW.community,'')),'') IS NULL OR NOT EXISTS(
  SELECT 1 FROM public.nigeria_ward_boundaries w WHERE lower(trim(w.state))=lower(trim(NEW.state)) AND lower(trim(w.lga))=lower(trim(NEW.lga)) AND lower(trim(w.ward))=lower(trim(NEW.community))
 ) THEN RAISE EXCEPTION 'Select a ward/community that belongs to the selected LGA.'; END IF;
 RETURN NEW;
END;$fn$;
CREATE OR REPLACE FUNCTION public.update_my_profile(p_display_name text,p_state text,p_lga text,p_community text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $fn$
DECLARE v_profile public.profiles%ROWTYPE; v_locality_changed boolean;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'You must be signed in.'; END IF;
 IF length(trim(coalesce(p_display_name,'')))<2 OR length(trim(p_display_name))>60 THEN RAISE EXCEPTION 'Display name must be between 2 and 60 characters.'; END IF;
 IF trim(coalesce(p_state,''))='' OR trim(coalesce(p_lga,''))='' OR trim(coalesce(p_community,''))='' THEN RAISE EXCEPTION 'State, LGA and community are required.'; END IF;
 SELECT * INTO v_profile FROM public.profiles WHERE id=auth.uid() FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Your profile could not be found.'; END IF;
 v_locality_changed:=lower(trim(v_profile.state)) IS DISTINCT FROM lower(trim(p_state)) OR lower(trim(v_profile.lga)) IS DISTINCT FROM lower(trim(p_lga)) OR lower(trim(v_profile.community)) IS DISTINCT FROM lower(trim(p_community));
 IF v_profile.display_name=trim(p_display_name) AND NOT v_locality_changed THEN RETURN jsonb_build_object('success',true,'unchanged',true,'locality_changed',false); END IF;
 IF v_profile.last_profile_edit_at IS NOT NULL AND v_profile.last_profile_edit_at>now()-interval '180 days' THEN RAISE EXCEPTION 'Profile editing is available once every 180 days.'; END IF;
 UPDATE public.profiles SET display_name=trim(p_display_name),state=trim(p_state),lga=trim(p_lga),community=trim(p_community),locality_verified=CASE WHEN v_locality_changed THEN false ELSE locality_verified END,last_profile_edit_at=now(),updated_at=now() WHERE id=auth.uid();
 RETURN jsonb_build_object('success',true,'locality_changed',v_locality_changed,'locality_verified',CASE WHEN v_locality_changed THEN false ELSE v_profile.locality_verified END);
END;$fn$;
REVOKE ALL ON FUNCTION public.update_my_profile(text,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.update_my_profile(text,text,text,text) TO authenticated;
