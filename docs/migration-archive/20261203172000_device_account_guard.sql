-- Privacy-preserving installation guard: one account per browser installation.
-- The client stores only a random UUID; the database stores its SHA-256 digest.
-- This deters multiple accounts on the same installation but is not hardware attestation.
CREATE TABLE IF NOT EXISTS public.device_installations (
  device_key_hash text PRIMARY KEY CHECK (length(device_key_hash) = 64),
  user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  first_seen_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.device_installations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.device_installations FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.claim_device_installation(p_device_key uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_hash text;
  v_owner uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in before registering this device.';
  END IF;
  IF p_device_key IS NULL THEN
    RAISE EXCEPTION 'A valid installation identifier is required.';
  END IF;
  v_hash := encode(extensions.digest(p_device_key::text, 'sha256'), 'hex');
  INSERT INTO public.device_installations(device_key_hash, user_id)
  VALUES (v_hash, auth.uid())
  ON CONFLICT (device_key_hash) DO NOTHING;
  SELECT user_id INTO v_owner
  FROM public.device_installations
  WHERE device_key_hash = v_hash
  FOR UPDATE;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'This app installation is already associated with another FixIt account. Sign in with that account or contact FixIt support if you believe this is an error.';
  END IF;
  UPDATE public.device_installations
  SET last_seen_at = now()
  WHERE device_key_hash = v_hash AND user_id = auth.uid();
  RETURN jsonb_build_object('success', true);
END;
$$;
REVOKE ALL ON FUNCTION public.claim_device_installation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_device_installation(uuid) TO authenticated;
