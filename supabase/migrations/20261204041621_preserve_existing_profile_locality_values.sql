CREATE OR REPLACE FUNCTION public.validate_profile_geography()
RETURNS trigger LANGUAGE plpgsql SET search_path=''
AS $fn$
BEGIN
 IF TG_OP='UPDATE' AND NEW.state IS NOT DISTINCT FROM OLD.state AND NEW.lga IS NOT DISTINCT FROM OLD.lga AND NEW.community IS NOT DISTINCT FROM OLD.community THEN RETURN NEW; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.nigeria_lga_boundaries b WHERE lower(trim(b.state_name))=lower(trim(NEW.state)) AND lower(trim(b.lga_name))=lower(trim(NEW.lga))) THEN RAISE EXCEPTION 'Select an LGA that belongs to the selected state.'; END IF;
 IF NULLIF(trim(coalesce(NEW.community,'')),'') IS NULL OR NOT EXISTS(
  SELECT 1 FROM public.nigeria_ward_boundaries w WHERE lower(trim(w.state))=lower(trim(NEW.state)) AND lower(trim(w.lga))=lower(trim(NEW.lga)) AND lower(trim(w.ward))=lower(trim(NEW.community))
 ) THEN RAISE EXCEPTION 'Select a ward/community that belongs to the selected LGA.'; END IF;
 RETURN NEW;
END;$fn$;
