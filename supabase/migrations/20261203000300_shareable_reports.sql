
ALTER TABLE public.needs
ADD COLUMN IF NOT EXISTS share_token uuid DEFAULT gen_random_uuid();

UPDATE public.needs SET share_token=gen_random_uuid()
WHERE share_token IS NULL;

ALTER TABLE public.needs
ALTER COLUMN share_token SET DEFAULT gen_random_uuid();

ALTER TABLE public.needs
ALTER COLUMN share_token SET NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS needs_share_token_unique
ON public.needs(share_token);
