-- Add opaque public share tokens to voting polls.
-- Existing polls receive unique tokens; new polls receive one automatically.
ALTER TABLE public.voting_polls
  ADD COLUMN IF NOT EXISTS share_token text;

UPDATE public.voting_polls
SET share_token = gen_random_uuid()::text
WHERE share_token IS NULL OR btrim(share_token) = '';

ALTER TABLE public.voting_polls
  ALTER COLUMN share_token SET DEFAULT gen_random_uuid()::text,
  ALTER COLUMN share_token SET NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS voting_polls_share_token_uidx
  ON public.voting_polls (share_token);

COMMENT ON COLUMN public.voting_polls.share_token IS
  'Opaque public sharing token used to open one published poll without exposing its database identifier.';
