-- Versioned announcement cycles preserve delivery history across resets.
CREATE TABLE IF NOT EXISTS public.fixit_email_announcement_state (
  id boolean PRIMARY KEY DEFAULT true CHECK (id IS TRUE),
  campaign_version integer NOT NULL DEFAULT 1 CHECK (campaign_version >= 1),
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.fixit_email_announcement_state(id,campaign_version)
VALUES (true,1) ON CONFLICT (id) DO NOTHING;
ALTER TABLE public.fixit_email_announcement_state ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.fixit_email_announcement_state FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.fixit_email_announcement_resets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  campaign_version integer NOT NULL,
  actor_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.fixit_email_announcement_resets ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.fixit_email_announcement_resets FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.fixit_reset_email_announcement_campaign(p_actor_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE next_version integer;
BEGIN
  IF p_actor_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles WHERE id=p_actor_id AND role='admin'
  ) THEN RAISE EXCEPTION 'Administrator access required.'; END IF;
  UPDATE public.fixit_email_announcement_state
    SET campaign_version=campaign_version+1,updated_by=p_actor_id,updated_at=now()
    WHERE id=true RETURNING campaign_version INTO next_version;
  IF next_version IS NULL THEN RAISE EXCEPTION 'Announcement campaign state is unavailable.'; END IF;
  INSERT INTO public.fixit_email_announcement_resets(campaign_version,actor_id)
    VALUES(next_version,p_actor_id);
  RETURN jsonb_build_object('campaign_version',next_version,'reset_at',now());
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_reset_email_announcement_campaign(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fixit_reset_email_announcement_campaign(uuid) TO service_role;

CREATE TABLE IF NOT EXISTS public.fixit_email_announcement_deliveries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  campaign_version integer NOT NULL,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'sending' CHECK (status IN ('sending','sent','failed')),
  provider_message_id text,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(campaign_version,user_id)
);
CREATE INDEX IF NOT EXISTS fixit_email_announcement_deliveries_cycle_status_idx
  ON public.fixit_email_announcement_deliveries(campaign_version,status);
ALTER TABLE public.fixit_email_announcement_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.fixit_email_announcement_deliveries FROM PUBLIC, anon, authenticated;

-- Carry forward the original December 13 announcement's successful deliveries
-- into cycle 1 so the new system does not resend those recipients by default.
INSERT INTO public.fixit_email_announcement_deliveries(
  campaign_version,user_id,status,provider_message_id,created_at,updated_at
)
SELECT 1,l.user_id,'sent',l.provider_message_id,l.delivered_at,l.delivered_at
FROM private.email_delivery_log l
WHERE l.email_type='fixit_service_announcement_20261213'
ON CONFLICT(campaign_version,user_id) DO NOTHING;

GRANT ALL ON public.fixit_email_announcement_state TO service_role;
GRANT ALL ON public.fixit_email_announcement_resets TO service_role;
GRANT ALL ON public.fixit_email_announcement_deliveries TO service_role;

CREATE OR REPLACE FUNCTION public.fixit_reserve_email_announcement_delivery(
  p_campaign_version integer,
  p_user_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE changed integer;
BEGIN
  INSERT INTO public.fixit_email_announcement_deliveries(
    campaign_version,user_id,status,last_error,created_at,updated_at
  ) VALUES(p_campaign_version,p_user_id,'sending',NULL,now(),now())
  ON CONFLICT(campaign_version,user_id) DO NOTHING;
  GET DIAGNOSTICS changed = ROW_COUNT;
  IF changed = 1 THEN RETURN true; END IF;

  UPDATE public.fixit_email_announcement_deliveries
  SET status='sending',last_error=NULL,updated_at=now()
  WHERE campaign_version=p_campaign_version
    AND user_id=p_user_id
    AND status='failed';
  GET DIAGNOSTICS changed = ROW_COUNT;
  RETURN changed = 1;
END;
$$;
REVOKE ALL ON FUNCTION public.fixit_reserve_email_announcement_delivery(integer,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fixit_reserve_email_announcement_delivery(integer,uuid) TO service_role;
