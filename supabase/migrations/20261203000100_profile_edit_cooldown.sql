
ALTER TABLE public.profiles
ADD COLUMN IF NOT EXISTS last_profile_edit_at timestamptz;

CREATE OR REPLACE FUNCTION public.enforce_profile_edit_cooldown()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path=public
AS $$
BEGIN
 IF auth.uid()=OLD.id AND (
  NEW.display_name IS DISTINCT FROM OLD.display_name OR
  NEW.state IS DISTINCT FROM OLD.state OR
  NEW.lga IS DISTINCT FROM OLD.lga OR
  NEW.community IS DISTINCT FROM OLD.community
 ) THEN
  IF OLD.last_profile_edit_at IS NOT NULL
     AND OLD.last_profile_edit_at > now()-interval '180 days'
  THEN
   RAISE EXCEPTION 'Profile editing is restricted to once every 180 days.';
  END IF;
  NEW.last_profile_edit_at:=now();
 END IF;
 RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profile_edit_cooldown ON public.profiles;

CREATE TRIGGER profile_edit_cooldown
BEFORE UPDATE ON public.profiles
FOR EACH ROW
EXECUTE FUNCTION public.enforce_profile_edit_cooldown();
