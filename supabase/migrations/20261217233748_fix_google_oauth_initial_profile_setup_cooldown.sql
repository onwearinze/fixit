-- Google OAuth locality completion is part of signup, not a profile edit.
-- Keep the 180-day cooldown for subsequent edits to an already-completed profile.

CREATE OR REPLACE FUNCTION public.update_my_profile(
  p_display_name text,
  p_state text,
  p_lga text,
  p_community text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_profile public.profiles%ROWTYPE;
  v_locality_changed boolean;
  v_initial_setup boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'You must be signed in.';
  END IF;

  IF length(trim(coalesce(p_display_name,''))) < 2
     OR length(trim(p_display_name)) > 60 THEN
    RAISE EXCEPTION 'Display name must be between 2 and 60 characters.';
  END IF;

  IF trim(coalesce(p_state,'')) = ''
     OR trim(coalesce(p_lga,'')) = ''
     OR trim(coalesce(p_community,'')) = '' THEN
    RAISE EXCEPTION 'State, LGA and community are required.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = auth.uid()
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Your profile could not be found.';
  END IF;

  -- Any missing locality component means the user is still completing
  -- initial onboarding (including after Google OAuth).
  v_initial_setup :=
    nullif(trim(coalesce(v_profile.state,'')), '') IS NULL
    OR nullif(trim(coalesce(v_profile.lga,'')), '') IS NULL
    OR nullif(trim(coalesce(v_profile.community,'')), '') IS NULL;

  v_locality_changed :=
    lower(trim(v_profile.state)) IS DISTINCT FROM lower(trim(p_state))
    OR lower(trim(v_profile.lga)) IS DISTINCT FROM lower(trim(p_lga))
    OR lower(trim(v_profile.community)) IS DISTINCT FROM lower(trim(p_community));

  IF v_profile.display_name = trim(p_display_name)
     AND NOT v_locality_changed THEN
    RETURN jsonb_build_object(
      'success', true,
      'unchanged', true,
      'locality_changed', false,
      'locality_verified', v_profile.locality_verified,
      'initial_setup', v_initial_setup
    );
  END IF;

  -- The cooldown applies only after the profile has already been completed.
  IF NOT v_initial_setup
     AND v_profile.last_profile_edit_at IS NOT NULL
     AND v_profile.last_profile_edit_at > now() - interval '180 days' THEN
    RAISE EXCEPTION 'Profile editing is available once every 180 days.';
  END IF;

  UPDATE public.profiles
  SET
    display_name = trim(p_display_name),
    state = trim(p_state),
    lga = trim(p_lga),
    community = trim(p_community),
    locality_verified = CASE WHEN v_initial_setup THEN v_profile.locality_verified ELSE false END,
    locality_verification_level = CASE WHEN v_initial_setup THEN v_profile.locality_verification_level ELSE 'none' END,
    last_profile_edit_at = CASE WHEN v_initial_setup THEN v_profile.last_profile_edit_at ELSE now() END,
    updated_at = now()
  WHERE id = auth.uid();

  RETURN jsonb_build_object(
    'success', true,
    'locality_changed', v_locality_changed,
    'locality_verified', CASE WHEN v_initial_setup THEN v_profile.locality_verified ELSE false END,
    'verification_reset', NOT v_initial_setup,
    'initial_setup', v_initial_setup
  );
END;
$function$;
