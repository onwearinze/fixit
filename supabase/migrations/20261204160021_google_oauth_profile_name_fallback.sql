CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_gender text;
  v_display_name text;
BEGIN
  v_gender := CASE
    WHEN NEW.raw_user_meta_data->>'gender' IN ('male','female','prefer_not_to_say')
    THEN NEW.raw_user_meta_data->>'gender'
    ELSE NULL
  END;
  v_display_name := COALESCE(
    NULLIF(trim(NEW.raw_user_meta_data->>'display_name'),''),
    NULLIF(trim(NEW.raw_user_meta_data->>'full_name'),''),
    NULLIF(trim(NEW.raw_user_meta_data->>'name'),''),
    NULLIF(trim(split_part(COALESCE(NEW.email,''),'@',1)),''),
    'FixIt member'
  );
  INSERT INTO public.profiles(id,display_name,state,lga,community)
  VALUES (NEW.id,v_display_name,
    COALESCE(NEW.raw_user_meta_data->>'state',''),
    COALESCE(NEW.raw_user_meta_data->>'lga',''),
    COALESCE(NEW.raw_user_meta_data->>'community',''));
  INSERT INTO public.profile_demographics(user_id,gender)
  VALUES (NEW.id,v_gender) ON CONFLICT (user_id) DO NOTHING;
  RETURN NEW;
END;
$function$;
