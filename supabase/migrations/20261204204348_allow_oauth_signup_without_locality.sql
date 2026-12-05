-- Exact source recovered from the live Supabase migration ledger.
-- Source-history recovery only: this migration is already applied in production.
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profile_locality_nonempty;
ALTER TABLE public.profiles ADD CONSTRAINT profile_locality_nonempty CHECK (((length(trim(state))=0 AND length(trim(lga))=0 AND length(trim(community))=0) OR (length(trim(state))>0 AND length(trim(lga))>0 AND length(trim(community))>0)));
CREATE OR REPLACE FUNCTION public.validate_profile_geography() RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $function$
BEGIN
 IF TG_OP='INSERT' AND length(trim(coalesce(NEW.state,'')))=0 AND length(trim(coalesce(NEW.lga,'')))=0 AND length(trim(coalesce(NEW.community,'')))=0 THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' AND lower(trim(coalesce(NEW.state,'')))=lower(trim(coalesce(OLD.state,''))) AND lower(trim(coalesce(NEW.lga,'')))=lower(trim(coalesce(OLD.lga,''))) AND lower(trim(coalesce(NEW.community,'')))=lower(trim(coalesce(OLD.community,''))) THEN RETURN NEW; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.nigeria_lga_boundaries b WHERE lower(trim(b.state_name))=lower(trim(NEW.state)) AND lower(trim(b.lga_name))=lower(trim(NEW.lga))) THEN RAISE EXCEPTION 'Select an LGA that belongs to the selected state.'; END IF;
 IF NULLIF(trim(coalesce(NEW.community,'')),'') IS NULL OR NOT EXISTS(SELECT 1 FROM public.nigeria_ward_boundaries w WHERE lower(trim(w.state))=lower(trim(NEW.state)) AND lower(trim(w.lga))=lower(trim(NEW.lga)) AND lower(trim(w.ward))=lower(trim(NEW.community))) THEN RAISE EXCEPTION 'Select a ward/community that belongs to the selected LGA.'; END IF;
 RETURN NEW;
END; $function$;
