-- Recovered from the active production function definition.
CREATE OR REPLACE FUNCTION public.fixit_refresh_qualifying_badge(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  q bigint;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN;
  END IF;

  -- Ledger rows cascade-delete with profiles. Do not recreate the public badge
  -- row after its parent profile has entered the deletion cascade.
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user_id) THEN
    RETURN;
  END IF;

  q := public.fixit_user_qualifying_points(p_user_id);
  INSERT INTO public.community_badge_public(user_id, badge, updated_at)
  VALUES (p_user_id, public.community_badge_for_points(q), now())
  ON CONFLICT (user_id)
  DO UPDATE SET badge = EXCLUDED.badge, updated_at = EXCLUDED.updated_at;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.fixit_refresh_qualifying_badge(uuid) FROM PUBLIC, anon, authenticated;
