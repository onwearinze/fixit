CREATE TABLE IF NOT EXISTS public.need_milestone_updates(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), milestone_id uuid NOT NULL REFERENCES public.need_milestones(id) ON DELETE CASCADE,
 update_text text NOT NULL CHECK(length(trim(update_text)) BETWEEN 5 AND 2000), evidence_paths text[] NOT NULL DEFAULT '{}',
 created_by uuid NOT NULL REFERENCES public.profiles(id), created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS need_milestone_updates_history_idx ON public.need_milestone_updates(milestone_id,created_at DESC);
ALTER TABLE public.need_milestone_updates ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS milestone_updates_public_read ON public.need_milestone_updates;
CREATE POLICY milestone_updates_public_read ON public.need_milestone_updates FOR SELECT TO anon,authenticated USING(true);
DROP POLICY IF EXISTS milestone_updates_admin_insert ON public.need_milestone_updates;
CREATE POLICY milestone_updates_admin_insert ON public.need_milestone_updates FOR INSERT TO authenticated WITH CHECK(public.is_admin() AND created_by=auth.uid());
GRANT SELECT ON public.need_milestone_updates TO anon,authenticated;
GRANT INSERT ON public.need_milestone_updates TO authenticated;
DROP POLICY IF EXISTS milestone_evidence_admin_upload ON storage.objects;
CREATE POLICY milestone_evidence_admin_upload ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='report-milestone-evidence' AND (storage.foldername(name))[1]=auth.uid()::text AND public.is_admin());
