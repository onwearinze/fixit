-- Reconstructed from the effective live table ACLs in Supabase project
-- ebfjtsswpxlgciozllsg. The live database currently grants ALL table privileges
-- to anon, authenticated and service_role on public.donations. RLS policies remain
-- the row-level access boundary. This is a faithful ACL snapshot, not a claim that
-- the original historical migration used identical SQL text.

revoke all privileges on table public.donations from public;
grant all privileges on table public.donations to anon;
grant all privileges on table public.donations to authenticated;
grant all privileges on table public.donations to service_role;
