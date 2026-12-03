-- Optional gender information is stored separately from the public-readable profile.
-- It is used only for aggregate voting research and never for locality verification.

CREATE TABLE IF NOT EXISTS public.profile_demographics (
  user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  gender text CHECK (gender IS NULL OR gender IN ('male', 'female', 'prefer_not_to_say')),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.profile_demographics ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "users read own demographic" ON public.profile_demographics;
CREATE POLICY "users read own demographic"
  ON public.profile_demographics FOR SELECT TO authenticated
  USING (user_id = auth.uid());

-- No direct write policy: gender changes go through the profile RPC.
GRANT SELECT ON public.profile_demographics TO authenticated;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_gender text;
BEGIN
  v_gender := CASE
    WHEN NEW.raw_user_meta_data->>'gender' IN ('male', 'female', 'prefer_not_to_say')
    THEN NEW.raw_user_meta_data->>'gender'
    ELSE NULL
  END;

  INSERT INTO public.profiles(id, display_name, state, lga, community)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data->>'display_name', 'FixIt member'),
    COALESCE(NEW.raw_user_meta_data->>'state', ''),
    COALESCE(NEW.raw_user_meta_data->>'lga', ''),
    COALESCE(NEW.raw_user_meta_data->>'community', '')
  );

  INSERT INTO public.profile_demographics(user_id, gender)
  VALUES (NEW.id, v_gender)
  ON CONFLICT (user_id) DO NOTHING;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_my_gender(p_gender text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'You must be signed in.';
  END IF;

  IF p_gender IS NOT NULL AND p_gender NOT IN ('male', 'female', 'prefer_not_to_say') THEN
    RAISE EXCEPTION 'Choose Male, Female, or Prefer not to say.';
  END IF;

  INSERT INTO public.profile_demographics(user_id, gender, updated_at)
  VALUES (auth.uid(), p_gender, now())
  ON CONFLICT (user_id) DO UPDATE
  SET gender = EXCLUDED.gender, updated_at = now();

  RETURN jsonb_build_object('success', true, 'message', 'Gender preference updated.');
END;
$$;

REVOKE ALL ON FUNCTION public.set_my_gender(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_my_gender(text) TO authenticated;
