
CREATE TABLE IF NOT EXISTS public.community_badge_public (
  user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  badge text NOT NULL DEFAULT 'New Contributor',
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.community_badge_public ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public can read community badges" ON public.community_badge_public;
CREATE POLICY "Public can read community badges"
  ON public.community_badge_public FOR SELECT TO anon, authenticated USING (true);
REVOKE ALL ON public.community_badge_public FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.community_badge_public TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.sync_community_badge_public()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_user_id uuid; v_user_ids uuid[]; v_total bigint;
BEGIN
  IF TG_OP = 'INSERT' THEN v_user_ids := ARRAY[NEW.user_id];
  ELSIF TG_OP = 'DELETE' THEN v_user_ids := ARRAY[OLD.user_id];
  ELSE v_user_ids := ARRAY[OLD.user_id, NEW.user_id];
  END IF;
  FOREACH v_user_id IN ARRAY v_user_ids LOOP
    IF v_user_id IS NULL THEN CONTINUE; END IF;
    IF EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = v_user_id) THEN
      SELECT COALESCE(sum(l.points), 0)::bigint INTO v_total
      FROM public.community_points_ledger l WHERE l.user_id = v_user_id;
      INSERT INTO public.community_badge_public(user_id,badge,updated_at)
      VALUES (v_user_id,public.community_badge_for_points(v_total),now())
      ON CONFLICT (user_id) DO UPDATE
      SET badge=EXCLUDED.badge,updated_at=EXCLUDED.updated_at;
    END IF;
  END LOOP;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.sync_community_badge_public() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.seed_community_badge_public()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_total bigint;
BEGIN
  SELECT COALESCE(sum(l.points),0)::bigint INTO v_total
  FROM public.community_points_ledger l WHERE l.user_id=NEW.id;
  INSERT INTO public.community_badge_public(user_id,badge,updated_at)
  VALUES (NEW.id,public.community_badge_for_points(v_total),now())
  ON CONFLICT (user_id) DO UPDATE
  SET badge=EXCLUDED.badge,updated_at=EXCLUDED.updated_at;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.seed_community_badge_public() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS community_points_sync_public_badge ON public.community_points_ledger;
CREATE TRIGGER community_points_sync_public_badge
AFTER INSERT OR UPDATE OR DELETE ON public.community_points_ledger
FOR EACH ROW EXECUTE FUNCTION public.sync_community_badge_public();
DROP TRIGGER IF EXISTS profiles_seed_public_badge ON public.profiles;
CREATE TRIGGER profiles_seed_public_badge
AFTER INSERT ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.seed_community_badge_public();

INSERT INTO public.community_badge_public(user_id,badge,updated_at)
SELECT p.id,public.community_badge_for_points(COALESCE(sum(l.points),0)::bigint),now()
FROM public.profiles p LEFT JOIN public.community_points_ledger l ON l.user_id=p.id
GROUP BY p.id
ON CONFLICT (user_id) DO UPDATE
SET badge=EXCLUDED.badge,updated_at=EXCLUDED.updated_at;

DROP VIEW public.community_member_reputation;
CREATE VIEW public.community_member_reputation
WITH (security_invoker = true)
AS SELECT user_id,badge FROM public.community_badge_public;
REVOKE ALL ON public.community_member_reputation FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.community_member_reputation TO anon, authenticated;

ALTER FUNCTION public.community_badge_for_points(bigint) SET search_path = '';

REVOKE ALL ON FUNCTION public.guard_govrep_reapplication() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_report_status_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.log_fixit_admin_report_update() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_govrep_application_decision() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_locality_review() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_milestone_update() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_report_milestone() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.run_fixit_admin_maintenance() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.run_fixit_admin_maintenance() TO authenticated;

DROP POLICY IF EXISTS "users mark own notifications read" ON public.community_notifications;
CREATE POLICY "users mark own notifications read" ON public.community_notifications
FOR UPDATE TO authenticated USING (user_id=(SELECT auth.uid()))
WITH CHECK (user_id=(SELECT auth.uid()));
DROP POLICY IF EXISTS "users read own notifications" ON public.community_notifications;
CREATE POLICY "users read own notifications" ON public.community_notifications
FOR SELECT TO authenticated USING ((user_id=(SELECT auth.uid())) OR is_staff());
DROP POLICY IF EXISTS "users read own community points" ON public.community_points_ledger;
CREATE POLICY "users read own community points" ON public.community_points_ledger
FOR SELECT TO authenticated USING ((user_id=(SELECT auth.uid())) OR is_staff());
DROP POLICY IF EXISTS "govrep_applicant_read_own" ON public.govrep_applications;
CREATE POLICY "govrep_applicant_read_own" ON public.govrep_applications
FOR SELECT TO authenticated USING ((user_id=(SELECT auth.uid())) OR is_admin());
DROP POLICY IF EXISTS "govrep_admin_read_all" ON public.govrep_applications;
DROP POLICY IF EXISTS "govrep_claim_votes_own_read" ON public.govrep_claim_votes;
CREATE POLICY "govrep_claim_votes_own_read" ON public.govrep_claim_votes
FOR SELECT TO authenticated USING (user_id=(SELECT auth.uid()));
DROP POLICY IF EXISTS "users create own locality request" ON public.locality_verification_requests;
CREATE POLICY "users create own locality request" ON public.locality_verification_requests
FOR INSERT TO authenticated WITH CHECK (user_id=(SELECT auth.uid()));
DROP POLICY IF EXISTS "users read own locality request" ON public.locality_verification_requests;
CREATE POLICY "users read own locality request" ON public.locality_verification_requests
FOR SELECT TO authenticated USING ((user_id=(SELECT auth.uid())) OR is_staff());
DROP POLICY IF EXISTS "challenges own insert" ON public.need_challenges;
CREATE POLICY "challenges own insert" ON public.need_challenges
FOR INSERT TO authenticated WITH CHECK (user_id=(SELECT auth.uid()));
DROP POLICY IF EXISTS "milestone_updates_admin_insert" ON public.need_milestone_updates;
CREATE POLICY "milestone_updates_admin_insert" ON public.need_milestone_updates
FOR INSERT TO authenticated WITH CHECK (is_admin() AND created_by=(SELECT auth.uid()));
DROP POLICY IF EXISTS "users read own vote" ON public.need_votes;
CREATE POLICY "users read own vote" ON public.need_votes
FOR SELECT TO authenticated USING ((user_id=(SELECT auth.uid())) OR is_staff());
DROP POLICY IF EXISTS "users read own demographic" ON public.profile_demographics;
CREATE POLICY "users read own demographic" ON public.profile_demographics
FOR SELECT TO authenticated USING (user_id=(SELECT auth.uid()));
