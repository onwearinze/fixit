-- Exact source recovered from the live Supabase migration ledger.
-- Source-history recovery only: this migration is already applied in production.
DROP TRIGGER IF EXISTS locality_state_auto_approval ON public.locality_verification_requests;
CREATE OR REPLACE FUNCTION public.auto_match_locality_lga() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','extensions' AS $function$
DECLARE matched_state text; matched_lga text; gps_point geometry;
BEGIN
 IF NEW.latitude IS NULL OR NEW.longitude IS NULL OR NEW.latitude NOT BETWEEN -90 AND 90 OR NEW.longitude NOT BETWEEN -180 AND 180 THEN RETURN NEW; END IF;
 gps_point:=ST_SetSRID(ST_MakePoint(NEW.longitude,NEW.latitude),4326);
 SELECT state_name,lga_name INTO matched_state,matched_lga FROM public.nigeria_lga_boundaries WHERE ST_Covers(boundary,gps_point) LIMIT 1;
 IF matched_lga IS NOT NULL THEN NEW.location_result:='location_captured'; NEW.verification_method:='gps_lga_boundary';
 ELSE NEW.location_result:='outside_nigeria'; NEW.verification_method:='gps_outside_nigeria'; END IF;
 RETURN NEW;
END; $function$;
COMMENT ON FUNCTION public.auto_match_locality_lga() IS 'Classifies captured GPS coordinates without changing declared residence or approving locality. Exact state/LGA/ward matching is enforced by submit_locality_location_request.';
