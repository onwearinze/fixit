CREATE TABLE IF NOT EXISTS public.push_notification_campaigns (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), campaign_type text NOT NULL CHECK(campaign_type IN ('report','poll','announcement')),
 title text NOT NULL CHECK(length(trim(title)) BETWEEN 1 AND 80), message text NOT NULL CHECK(length(trim(message)) BETWEEN 1 AND 240),
 target_scope text NOT NULL CHECK(target_scope IN ('national','state','lga','community')), state text, lga text, community text, related_id uuid,
 target_count integer NOT NULL DEFAULT 0, delivered_count integer NOT NULL DEFAULT 0, failed_count integer NOT NULL DEFAULT 0,
 created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL, created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS public.push_notification_deliveries (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, campaign_id uuid NOT NULL REFERENCES public.push_notification_campaigns(id) ON DELETE CASCADE,
 user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL, subscription_id uuid, status text NOT NULL CHECK(status IN ('delivered','failed','expired')),
 error_code integer, created_at timestamptz NOT NULL DEFAULT now());
CREATE UNIQUE INDEX IF NOT EXISTS push_notification_campaign_dedupe ON public.push_notification_campaigns(campaign_type,related_id) WHERE related_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS push_notification_deliveries_campaign_idx ON public.push_notification_deliveries(campaign_id,status);
ALTER TABLE public.push_notification_campaigns ENABLE ROW LEVEL SECURITY; ALTER TABLE public.push_notification_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.push_notification_campaigns,public.push_notification_deliveries FROM public,anon,authenticated;
GRANT SELECT ON public.push_notification_campaigns,public.push_notification_deliveries TO authenticated;
DROP POLICY IF EXISTS "admins read push campaigns" ON public.push_notification_campaigns;
CREATE POLICY "admins read push campaigns" ON public.push_notification_campaigns FOR SELECT TO authenticated USING(EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.role='admin'));
DROP POLICY IF EXISTS "admins read push deliveries" ON public.push_notification_deliveries;
CREATE POLICY "admins read push deliveries" ON public.push_notification_deliveries FOR SELECT TO authenticated USING(EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.role='admin'));
