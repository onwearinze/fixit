-- Adds search, official locality selector RPCs, report milestones and LGA-wide report scope.
ALTER TABLE public.needs ADD COLUMN IF NOT EXISTS locality_scope text NOT NULL DEFAULT 'community';
ALTER TABLE public.needs DROP CONSTRAINT IF EXISTS needs_locality_scope_check;
ALTER TABLE public.needs ADD CONSTRAINT needs_locality_scope_check CHECK(locality_scope IN ('community','lga'));
ALTER TABLE public.needs DROP CONSTRAINT IF EXISTS needs_location_scope_consistency;
ALTER TABLE public.needs ADD CONSTRAINT needs_location_scope_consistency CHECK((locality_scope='lga' AND community IS NULL) OR locality_scope='community');

CREATE TABLE IF NOT EXISTS public.report_milestones (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 need_id uuid NOT NULL REFERENCES public.needs(id) ON DELETE CASCADE,
 title text NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 140),
 description text NOT NULL CHECK(length(trim(description)) BETWEEN 2 AND 2000),
 status text NOT NULL DEFAULT 'planned' CHECK(status IN ('planned','in_progress','completed','paused')),
 evidence text[] NOT NULL DEFAULT '{}',
 completed_at timestamptz,
 created_by uuid NOT NULL REFERENCES public.profiles(id),
 updated_by uuid NOT NULL REFERENCES public.profiles(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS report_milestones_need_idx ON public.report_milestones(need_id,created_at);
ALTER TABLE public.report_milestones ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS report_milestones_public_read ON public.report_milestones;
CREATE POLICY report_milestones_public_read ON public.report_milestones FOR SELECT TO anon,authenticated USING(true);
DROP POLICY IF EXISTS report_milestones_admin_insert ON public.report_milestones;
CREATE POLICY report_milestones_admin_insert ON public.report_milestones FOR INSERT TO authenticated WITH CHECK(public.is_admin() AND created_by=(SELECT auth.uid()) AND updated_by=(SELECT auth.uid()));
DROP POLICY IF EXISTS report_milestones_admin_update ON public.report_milestones;
CREATE POLICY report_milestones_admin_update ON public.report_milestones FOR UPDATE TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin() AND updated_by=(SELECT auth.uid()));
DROP POLICY IF EXISTS report_milestones_admin_delete ON public.report_milestones;
CREATE POLICY report_milestones_admin_delete ON public.report_milestones FOR DELETE TO authenticated USING(public.is_admin());
GRANT SELECT ON public.report_milestones TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.report_milestones TO authenticated;

INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES('govrep-documents','govrep-documents',false,10485760,ARRAY['image/jpeg','image/png','application/pdf'])
ON CONFLICT(id) DO UPDATE SET public=false,file_size_limit=10485760,allowed_mime_types=EXCLUDED.allowed_mime_types;
DROP POLICY IF EXISTS govrep_documents_owner_upload ON storage.objects;
CREATE POLICY govrep_documents_owner_upload ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='govrep-documents' AND (storage.foldername(name))[1]=(SELECT auth.uid())::text);
DROP POLICY IF EXISTS govrep_documents_owner_read ON storage.objects;
CREATE POLICY govrep_documents_owner_read ON storage.objects FOR SELECT TO authenticated USING(bucket_id='govrep-documents' AND ((storage.foldername(name))[1]=(SELECT auth.uid())::text OR public.is_admin()));
DROP POLICY IF EXISTS govrep_documents_owner_delete ON storage.objects;
CREATE POLICY govrep_documents_owner_delete ON storage.objects FOR DELETE TO authenticated USING(bucket_id='govrep-documents' AND (storage.foldername(name))[1]=(SELECT auth.uid())::text);

CREATE OR REPLACE FUNCTION public.fixit_search(p_query text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='public' AS $$
DECLARE q text:=lower(trim(COALESCE(p_query,''))); r jsonb; p jsonb;
BEGIN
 IF length(q)<2 THEN RETURN jsonb_build_object('reports','[]'::jsonb,'polls','[]'::jsonb); END IF;
 SELECT COALESCE(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO r FROM (
  SELECT id,title,description,state,lga,community,locality_scope,category,status,created_at,share_token
  FROM public.needs WHERE lower(concat_ws(' ',title,description,state,lga,community,category)) LIKE '%'||q||'%'
  ORDER BY created_at DESC LIMIT 50
 ) x;
 SELECT COALESCE(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO p FROM (
  SELECT id,title,description,poll_type,geographic_scope,state,lga,community,starts_at,ends_at,status
  FROM public.voting_polls WHERE status='published' AND lower(concat_ws(' ',title,description,poll_type,geographic_scope,state,lga,community)) LIKE '%'||q||'%'
  ORDER BY created_at DESC LIMIT 50
 ) x;
 RETURN jsonb_build_object('reports',r,'polls',p);
END $$;
CREATE OR REPLACE FUNCTION public.get_fixit_lgas(p_state text)
RETURNS TABLE(lga_name text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path='public' AS $$
 SELECT DISTINCT lga FROM public.nigeria_ward_boundaries WHERE lower(state)=lower(p_state) AND boundary IS NOT NULL ORDER BY lga;
$$;
CREATE OR REPLACE FUNCTION public.get_fixit_wards(p_state text,p_lga text)
RETURNS TABLE(ward_name text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path='public' AS $$
 SELECT DISTINCT ward FROM public.nigeria_ward_boundaries WHERE lower(state)=lower(p_state) AND lower(lga)=lower(p_lga) AND boundary IS NOT NULL ORDER BY ward;
$$;
REVOKE ALL ON FUNCTION public.fixit_search(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_fixit_lgas(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_fixit_wards(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixit_search(text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_fixit_lgas(text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_fixit_wards(text,text) TO anon,authenticated;
