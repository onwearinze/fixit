
CREATE TABLE IF NOT EXISTS public.site_content (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 content_key text UNIQUE NOT NULL,
 title text NOT NULL DEFAULT '',
 body text NOT NULL DEFAULT '',
 published boolean NOT NULL DEFAULT true,
 updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
 updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.site_content ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public can read published site content"
ON public.site_content;

CREATE POLICY "Public can read published site content"
ON public.site_content FOR SELECT
TO anon,authenticated
USING (published=true OR public.is_admin());

DROP POLICY IF EXISTS "Admins manage site content"
ON public.site_content;

CREATE POLICY "Admins manage site content"
ON public.site_content FOR ALL
TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());

GRANT SELECT ON public.site_content TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.site_content TO authenticated;

INSERT INTO public.site_content(content_key,title,body)
VALUES(
 'about',
 'About FixIt 9ja',
 'FixIt 9ja connects communities with the needs that matter most.'
)
ON CONFLICT(content_key) DO NOTHING;
