-- Exact source recovered from the live Supabase migration ledger.
-- Source-history recovery only: this migration is already applied in production.
ALTER TABLE public.locality_verification_requests DROP CONSTRAINT IF EXISTS locality_verification_requests_location_result_check;
ALTER TABLE public.locality_verification_requests ADD CONSTRAINT locality_verification_requests_location_result_check CHECK (location_result=ANY(ARRAY['not_checked','location_captured','state_match_unconfirmed','community_match','state_mismatch','unavailable','community_verified','lga_verified','ward_mismatch_or_low_accuracy','manual_review']::text[]));
ALTER TABLE public.locality_verification_requests DROP CONSTRAINT IF EXISTS locality_verification_requests_verification_method_check;
ALTER TABLE public.locality_verification_requests ADD CONSTRAINT locality_verification_requests_verification_method_check CHECK (verification_method=ANY(ARRAY['manual','device_location','community_witness','gps_lga_boundary','gps_ward_boundary','gps_lga_point_with_boundary_margin']::text[]));
