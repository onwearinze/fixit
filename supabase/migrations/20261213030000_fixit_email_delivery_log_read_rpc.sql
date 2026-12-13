-- Securely read email delivery history without exposing the private schema.
-- Only service_role may execute this function.

CREATE OR REPLACE FUNCTION public.engagement_get_email_delivery_log(
  p_email_type text
)
RETURNS TABLE(user_id uuid)
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT DISTINCT l.user_id
  FROM private.email_delivery_log AS l
  WHERE l.email_type = p_email_type;
$function$;

REVOKE ALL ON FUNCTION public.engagement_get_email_delivery_log(text)
FROM PUBLIC;

REVOKE ALL ON FUNCTION public.engagement_get_email_delivery_log(text)
FROM anon, authenticated;

GRANT EXECUTE ON FUNCTION public.engagement_get_email_delivery_log(text)
TO service_role;
