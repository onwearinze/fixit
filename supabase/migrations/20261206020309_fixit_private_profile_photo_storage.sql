UPDATE storage.buckets SET public=false WHERE id='profile-photos';
DROP POLICY IF EXISTS "profile photos public read" ON storage.objects;
DROP POLICY IF EXISTS "profile photos owner and admin read" ON storage.objects;
CREATE POLICY "profile photos owner and admin read"
ON storage.objects FOR SELECT TO authenticated
USING (bucket_id='profile-photos' AND ((storage.foldername(name))[1]=(SELECT auth.uid())::text OR public.is_admin()));
CREATE OR REPLACE FUNCTION public.set_my_avatar(p_avatar_url text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in required.'; END IF;
 IF p_avatar_url IS NOT NULL AND
   (length(p_avatar_url)>500 OR (storage.foldername(p_avatar_url))[1]<>(auth.uid())::text) THEN
   RAISE EXCEPTION 'Profile photo path must belong to your account.';
 END IF;
 UPDATE public.profiles SET avatar_url=p_avatar_url,updated_at=now() WHERE id=auth.uid();
END;
$$;
REVOKE ALL ON FUNCTION public.set_my_avatar(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_my_avatar(text) TO authenticated;
UPDATE public.profiles
SET avatar_url=regexp_replace(avatar_url,'.*/storage/v1/object/public/profile-photos/','')
WHERE avatar_url LIKE '%/storage/v1/object/public/profile-photos/%';