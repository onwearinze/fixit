UPDATE storage.buckets SET public=true WHERE id='need-evidence';
DROP POLICY IF EXISTS public_read_report_evidence ON storage.objects;
CREATE POLICY public_read_report_evidence ON storage.objects FOR SELECT TO anon,authenticated USING(bucket_id='need-evidence');
