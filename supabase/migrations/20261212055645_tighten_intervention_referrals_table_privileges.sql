-- Preserve public accountability reads and staff-managed referral updates.
-- Remove unnecessary write and table-level privileges from anonymous visitors.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
ON TABLE public.referrals FROM anon;

-- Authenticated staff retain INSERT/UPDATE/DELETE subject to the existing staff RLS policy.
-- Remove TRUNCATE and other unnecessary elevated table privileges.
REVOKE TRUNCATE, REFERENCES, TRIGGER
ON TABLE public.referrals FROM authenticated;

GRANT SELECT ON TABLE public.referrals TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON TABLE public.referrals TO authenticated;
