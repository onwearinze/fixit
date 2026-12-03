-- Profile photos
ALTER TABLE public.profiles
ADD COLUMN IF NOT EXISTS avatar_url text;

-- Keep reports when their author deletes their account
ALTER TABLE public.needs
ALTER COLUMN reporter_id DROP NOT NULL;

ALTER TABLE public.needs
DROP CONSTRAINT IF EXISTS needs_reporter_id_fkey;

ALTER TABLE public.needs
ADD CONSTRAINT needs_reporter_id_fkey
FOREIGN KEY (reporter_id)
REFERENCES public.profiles(id)
ON DELETE SET NULL;

-- Profile photo storage
INSERT INTO storage.buckets
(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'profile-photos',
  'profile-photos',
  true,
  5242880,
  ARRAY['image/jpeg','image/png','image/webp']
)
ON CONFLICT (id) DO UPDATE
SET public = true,
    file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/jpeg','image/png','image/webp'];

DROP POLICY IF EXISTS "profile photos public read" ON storage.objects;
CREATE POLICY "profile photos public read"
ON storage.objects FOR SELECT
TO anon, authenticated
USING (bucket_id = 'profile-photos');

DROP POLICY IF EXISTS "users upload own profile photo" ON storage.objects;
CREATE POLICY "users upload own profile photo"
ON storage.objects FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'profile-photos'
  AND (storage.foldername(name))[1] = auth.uid()::text
);

DROP POLICY IF EXISTS "users update own profile photo" ON storage.objects;
CREATE POLICY "users update own profile photo"
ON storage.objects FOR UPDATE
TO authenticated
USING (
  bucket_id = 'profile-photos'
  AND (storage.foldername(name))[1] = auth.uid()::text
)
WITH CHECK (
  bucket_id = 'profile-photos'
  AND (storage.foldername(name))[1] = auth.uid()::text
);

DROP POLICY IF EXISTS "users delete own profile photo" ON storage.objects;
CREATE POLICY "users delete own profile photo"
ON storage.objects FOR DELETE
TO authenticated
USING (
  bucket_id = 'profile-photos'
  AND (storage.foldername(name))[1] = auth.uid()::text
);

CREATE OR REPLACE FUNCTION public.set_my_avatar(p_avatar_url text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in required.';
  END IF;

  IF p_avatar_url IS NOT NULL AND length(p_avatar_url) > 1000 THEN
    RAISE EXCEPTION 'Profile photo URL is too long.';
  END IF;

  UPDATE public.profiles
  SET avatar_url = p_avatar_url, updated_at = now()
  WHERE id = auth.uid();
END;
$$;

REVOKE ALL ON FUNCTION public.set_my_avatar(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_avatar(text) TO authenticated;
