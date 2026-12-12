-- These tables are internal ingestion/mapping or private ballot storage.
-- Application access is provided through controlled SECURITY DEFINER RPCs, not direct table grants.
REVOKE ALL PRIVILEGES ON TABLE public.nigeria_lga_boundary_import FROM PUBLIC, anon, authenticated;
REVOKE ALL PRIVILEGES ON TABLE public.ward_objectid_mapping FROM PUBLIC, anon, authenticated;
REVOKE ALL PRIVILEGES ON TABLE public.voting_ballots FROM PUBLIC, anon, authenticated;
