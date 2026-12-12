CREATE OR REPLACE FUNCTION public.review_locality_request(p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE req public.locality_verification_requests%ROWTYPE;
BEGIN
  IF NOT public.is_staff() THEN
    RAISE EXCEPTION 'Authorised FixIt staff only.';
  END IF;
  IF public.is_admin() AND coalesce(auth.jwt()->>'aal','aal1') <> 'aal2' THEN
    RAISE EXCEPTION 'Administrator authenticator verification (AAL2) is required.';
  END IF;

  SELECT * INTO req
  FROM public.locality_verification_requests
  WHERE id=p_request_id
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'Verification request not found.'; END IF;
  IF req.status<>'pending' THEN RAISE EXCEPTION 'This request has already been reviewed.'; END IF;

  UPDATE public.locality_verification_requests
  SET status=CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
      review_note=p_note,
      reviewer_id=auth.uid(),
      reviewed_at=now()
  WHERE id=p_request_id;

  UPDATE public.profiles
  SET locality_verified=p_approve,
      locality_verification_level=CASE WHEN p_approve THEN 'community' ELSE 'none' END,
      state=CASE WHEN p_approve THEN req.state ELSE state END,
      lga=CASE WHEN p_approve THEN req.lga ELSE lga END,
      community=CASE WHEN p_approve THEN req.community ELSE community END,
      updated_at=now()
  WHERE id=req.user_id;

  INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details)
  VALUES(auth.uid(),CASE WHEN p_approve THEN 'locality_approved' ELSE 'locality_rejected' END,
    'locality_verification_request',p_request_id,jsonb_build_object('user_id',req.user_id,'note',p_note,'verification_level',CASE WHEN p_approve THEN 'community' ELSE 'none' END));

  RETURN jsonb_build_object('success',true,'message',CASE WHEN p_approve THEN 'Community locality approved.' ELSE 'Locality request rejected.' END);
END;
$function$;

CREATE OR REPLACE FUNCTION public.run_fixit_admin_maintenance()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare closed_requests integer;
begin
 if auth.uid() is null or not public.is_admin() or coalesce(auth.jwt()->>'aal','aal1') <> 'aal2' then
   raise exception 'Administrator authenticator verification (AAL2) is required.';
 end if;
 closed_requests:=public.cleanup_stale_locality_requests();
 return jsonb_build_object('closed_stale_locality_requests',closed_requests);
end
$function$;
