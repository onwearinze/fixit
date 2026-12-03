
ALTER TABLE public.need_votes
ADD COLUMN IF NOT EXISTS identity_public boolean
NOT NULL DEFAULT false;

COMMENT ON COLUMN public.need_votes.identity_public IS
'Whether the voter permits their identity to be displayed publicly on a challenge.';
