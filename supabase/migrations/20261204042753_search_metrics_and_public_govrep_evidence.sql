CREATE OR REPLACE FUNCTION public.fixit_search(p_query text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='public' AS $$
DECLARE q text:=lower(trim(COALESCE(p_query,''))); r jsonb; p jsonb;
BEGIN
 IF length(q)<2 THEN RETURN jsonb_build_object('reports','[]'::jsonb,'polls','[]'::jsonb); END IF;
 SELECT COALESCE(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO r FROM (
  SELECT * FROM public.needs_with_metrics
  WHERE lower(concat_ws(' ',title,description,state,lga,community,category)) LIKE '%'||q||'%'
  ORDER BY created_at DESC LIMIT 100
 ) x;
 SELECT COALESCE(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO p FROM (
  SELECT id,title,description,poll_type,geographic_scope,state,lga,community,starts_at,ends_at,status
  FROM public.voting_polls WHERE status='published' AND lower(concat_ws(' ',title,description,poll_type,geographic_scope,state,lga,community)) LIKE '%'||q||'%'
  ORDER BY created_at DESC LIMIT 50
 ) x;
 RETURN jsonb_build_object('reports',r,'polls',p);
END $$;
REVOKE ALL ON FUNCTION public.fixit_search(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixit_search(text) TO anon,authenticated;
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES('govrep-evidence','govrep-evidence',true,10485760,ARRAY['image/jpeg','image/png','application/pdf'])
ON CONFLICT(id) DO UPDATE SET public=true,file_size_limit=10485760,allowed_mime_types=EXCLUDED.allowed_mime_types;
DROP POLICY IF EXISTS govrep_evidence_owner_upload ON storage.objects;
CREATE POLICY govrep_evidence_owner_upload ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='govrep-evidence' AND (storage.foldername(name))[1]=(SELECT auth.uid())::text);
DROP POLICY IF EXISTS govrep_evidence_owner_delete ON storage.objects;
CREATE POLICY govrep_evidence_owner_delete ON storage.objects FOR DELETE TO authenticated USING(bucket_id='govrep-evidence' AND (storage.foldername(name))[1]=(SELECT auth.uid())::text);
