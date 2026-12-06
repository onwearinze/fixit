CREATE OR REPLACE FUNCTION public.leave_volunteer_role()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_app public.volunteer_applications%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in first.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=auth.uid() AND role='volunteer'::public.fixit_role) THEN
   RAISE EXCEPTION 'You are not an active volunteer.';
 END IF;
 SELECT * INTO v_app FROM public.volunteer_applications
 WHERE user_id=auth.uid() AND status='approved' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'No active volunteer appointment was found.'; END IF;
 UPDATE public.volunteer_applications SET status='withdrawn',updated_at=now(),
   review_note='Volunteer voluntarily left the role.'
 WHERE id=v_app.id;
 UPDATE public.profiles SET role='user'::public.fixit_role,updated_at=now() WHERE id=auth.uid();
 RETURN jsonb_build_object('success',true,'message','You have left the volunteer role. The LGA position is available again.');
END;
$$;
REVOKE ALL ON FUNCTION public.leave_volunteer_role() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.leave_volunteer_role() TO authenticated;

CREATE OR REPLACE FUNCTION public.prevent_volunteer_locality_change()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
 IF OLD.role='volunteer'::public.fixit_role AND
   (lower(trim(COALESCE(NEW.state,'')))<>lower(trim(COALESCE(OLD.state,''))) OR
    lower(trim(COALESCE(NEW.lga,'')))<>lower(trim(COALESCE(OLD.lga,'')))) THEN
   RAISE EXCEPTION 'Leave your volunteer role before changing your registered state or LGA.';
 END IF;
 RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS profiles_prevent_volunteer_locality_change ON public.profiles;
CREATE TRIGGER profiles_prevent_volunteer_locality_change
BEFORE UPDATE OF state,lga ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.prevent_volunteer_locality_change();
REVOKE ALL ON FUNCTION public.prevent_volunteer_locality_change() FROM PUBLIC, anon, authenticated;