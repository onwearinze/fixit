-- Restrict referral records to the existing staff policy.
-- The public-read policy exposed recipient names, response notes, evidence paths,
-- creator IDs and related referral metadata to anonymous visitors.
DROP POLICY IF EXISTS "referrals public read" ON public.referrals;
REVOKE SELECT ON TABLE public.referrals FROM PUBLIC, anon;

-- The scheduled seasonal cleanup is an internal maintenance function, not a
-- public RPC. The cron job runs as its configured database owner; service_role
-- retains explicit execution for controlled maintenance workflows.
REVOKE ALL ON FUNCTION public.cleanup_fixit_seasonal_themes_2027() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cleanup_fixit_seasonal_themes_2027() TO service_role;
