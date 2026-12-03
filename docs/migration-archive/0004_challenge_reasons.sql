-- FixIt 9ja: challenge reason length and identity privacy

ALTER TABLE public.need_challenges
ADD COLUMN IF NOT EXISTS is_public boolean NOT NULL DEFAULT false;

-- Existing challenges are retained. New and updated reasons must be 30–150 characters.
ALTER TABLE public.need_challenges
DROP CONSTRAINT IF EXISTS need_challenges_reason_length;

ALTER TABLE public.need_challenges
ADD CONSTRAINT need_challenges_reason_length
CHECK (length(trim(reason)) BETWEEN 30 AND 150);

-- Replace the existing voting function while preserving locality restrictions.
DROP FUNCTION IF EXISTS public.cast_need_vote(uuid, public.vote_type, text);
CREATE OR REPLACE FUNCTION public.cast_need_vote(
  p_need_id uuid,
  p_vote_type public.vote_type,
  p_reason text DEFAULT NULL,
  p_challenger_public boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  prof public.profiles%ROWTYPE;
  n public.needs%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in to vote.';
  END IF;

  SELECT * INTO prof
  FROM public.profiles
  WHERE id = auth.uid();

  IF NOT FOUND OR NOT prof.locality_verified THEN
    RAISE EXCEPTION 'Your locality must be verified before voting.';
  END IF;

  SELECT * INTO n
  FROM public.needs
  WHERE id = p_need_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'This report could not be found.';
  END IF;

  IF n.status IN ('rejected','duplicate','resolved','archived') THEN
    RAISE EXCEPTION 'Voting is closed for this report.';
  END IF;

  IF lower(trim(prof.state)) <> lower(trim(n.state))
     OR lower(trim(prof.lga)) <> lower(trim(n.lga))
     OR lower(trim(prof.community)) <> lower(trim(n.community)) THEN
    RAISE EXCEPTION 'Only verified residents of the affected community can vote on this report.';
  END IF;

  IF p_vote_type = 'challenge'
     AND (p_reason IS NULL OR length(trim(p_reason)) NOT BETWEEN 30 AND 150) THEN
    RAISE EXCEPTION 'A challenge reason must contain between 30 and 150 characters.';
  END IF;

  INSERT INTO public.need_votes(need_id,user_id,vote)
  VALUES(p_need_id,auth.uid(),p_vote_type)
  ON CONFLICT(need_id,user_id)
  DO UPDATE SET vote=EXCLUDED.vote,updated_at=now();

  IF p_vote_type = 'challenge' THEN
    INSERT INTO public.need_challenges(need_id,user_id,reason,is_public)
    VALUES(p_need_id,auth.uid(),trim(p_reason),coalesce(p_challenger_public,false))
    ON CONFLICT(need_id,user_id)
    DO UPDATE SET
      reason=EXCLUDED.reason,
      is_public=EXCLUDED.is_public,
      created_at=now();
  ELSE
    DELETE FROM public.need_challenges
    WHERE need_id=p_need_id AND user_id=auth.uid();
  END IF;

  RETURN jsonb_build_object(
    'success',true,
    'message','Your community vote has been recorded.'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.cast_need_vote(uuid,public.vote_type,text,boolean)
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.cast_need_vote(uuid,public.vote_type,text,boolean)
TO authenticated;

-- Public view exposes names only when the challenger opts in.
CREATE OR REPLACE VIEW public.public_need_challenges AS
SELECT
  c.id,
  c.need_id,
  c.reason,
  c.created_at,
  c.is_public,
  CASE
    WHEN c.is_public THEN p.display_name
    ELSE 'Community member'
  END AS challenger_name
FROM public.need_challenges c
LEFT JOIN public.profiles p ON p.id=c.user_id;

GRANT SELECT ON public.public_need_challenges TO anon, authenticated;
