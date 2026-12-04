INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES('govrep-documents','govrep-documents',false,10485760,ARRAY['image/jpeg','image/png','application/pdf'])
ON CONFLICT(id) DO UPDATE SET public=false,file_size_limit=10485760,allowed_mime_types=EXCLUDED.allowed_mime_types;
DROP POLICY IF EXISTS govrep_documents_owner_upload ON storage.objects;
CREATE POLICY govrep_documents_owner_upload ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='govrep-documents' AND (storage.foldername(name))[1]=(SELECT auth.uid())::text);
DROP POLICY IF EXISTS govrep_documents_owner_read ON storage.objects;
CREATE POLICY govrep_documents_owner_read ON storage.objects FOR SELECT TO authenticated USING(bucket_id='govrep-documents' AND ((storage.foldername(name))[1]=(SELECT auth.uid())::text OR public.is_admin()));
DROP POLICY IF EXISTS govrep_documents_owner_delete ON storage.objects;
CREATE POLICY govrep_documents_owner_delete ON storage.objects FOR DELETE TO authenticated USING(bucket_id='govrep-documents' AND (storage.foldername(name))[1]=(SELECT auth.uid())::text);
