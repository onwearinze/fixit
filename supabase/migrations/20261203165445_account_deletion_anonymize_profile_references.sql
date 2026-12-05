-- Exact source recovered from the live Supabase migration ledger.
-- Source-history recovery only: this migration is already applied in production.
ALTER TABLE public.audit_logs DROP CONSTRAINT IF EXISTS audit_logs_actor_id_fkey,
 ADD CONSTRAINT audit_logs_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.donations DROP CONSTRAINT IF EXISTS donations_donor_id_fkey,
 ADD CONSTRAINT donations_donor_id_fkey FOREIGN KEY (donor_id) REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.interventions DROP CONSTRAINT IF EXISTS interventions_created_by_fkey,
 ADD CONSTRAINT interventions_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.locality_verification_requests DROP CONSTRAINT IF EXISTS locality_verification_requests_reviewer_id_fkey,
 ADD CONSTRAINT locality_verification_requests_reviewer_id_fkey FOREIGN KEY (reviewer_id) REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.needs DROP CONSTRAINT IF EXISTS needs_verified_by_fkey,
 ADD CONSTRAINT needs_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.referrals DROP CONSTRAINT IF EXISTS referrals_created_by_fkey,
 ADD CONSTRAINT referrals_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;
