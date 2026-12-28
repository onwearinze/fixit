-- FixIt profile Phase 5 and badge NFT Phase 6 foundation.
-- Applied to the FixIt production Supabase project on 2026-12-28.
-- NFT minting remains disabled and implementation_ready=false.

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS avatar_badge text
  CHECK (avatar_badge IS NULL OR avatar_badge IN (
    'Beginner','Contributor','Community Advocate','Change Maker',
    'Community Champion','Ruby','Diamond'
  ));

CREATE OR REPLACE FUNCTION public.set_my_badge_avatar(p_badge text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in to update your profile avatar.';
  END IF;

  IF p_badge IS NOT NULL THEN
    IF p_badge NOT IN (
      'Beginner','Contributor','Community Advocate','Change Maker',
      'Community Champion','Ruby','Diamond'
    ) THEN
      RAISE EXCEPTION 'Unknown FixIt achievement badge.';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM public.community_badges_earned
      WHERE user_id = auth.uid() AND badge = p_badge
    ) THEN
      RAISE EXCEPTION 'You can only select a badge you have permanently earned.';
    END IF;
  END IF;

  UPDATE public.profiles
     SET avatar_badge = p_badge
   WHERE id = auth.uid();

  IF NOT FOUND THEN
    RAISE EXCEPTION 'FixIt profile not found.';
  END IF;

  RETURN jsonb_build_object('success', true, 'avatar_badge', p_badge);
END;
$$;
REVOKE ALL ON FUNCTION public.set_my_badge_avatar(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_my_badge_avatar(text) TO authenticated;

-- Admin control is deliberately not switchable until the Edge Function and
-- Devnet signer secrets have been configured and deployed.
INSERT INTO public.fixit_feature_flags
  (key,label,description,enabled,sensitive,implementation_ready)
VALUES
  ('badge_nft_minting_enabled',
   'Badge NFT minting (Solana Devnet)',
   'Allows verified members to mint each permanently earned FixIt badge as a Metaplex Core NFT on Solana Devnet. Requires the mint-badge-nft Edge Function and Devnet signer secrets.',
   false,true,false)
ON CONFLICT (key) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.fixit_badge_nft_claims (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  badge text NOT NULL CHECK (badge IN (
    'Beginner','Contributor','Community Advocate','Change Maker',
    'Community Champion','Ruby','Diamond'
  )),
  wallet_address text NOT NULL CHECK (length(wallet_address) BETWEEN 32 AND 44),
  wallet_signature_nonce text NOT NULL UNIQUE CHECK (length(wallet_signature_nonce) BETWEEN 16 AND 100),
  network text NOT NULL DEFAULT 'devnet' CHECK (network='devnet'),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','minted','failed')),
  asset_address text,
  transaction_signature text,
  metadata_uri text,
  error_message text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fixit_badge_nft_claims_user_badge_key UNIQUE(user_id,badge)
);
CREATE INDEX IF NOT EXISTS fixit_badge_nft_claims_user_created_idx
  ON public.fixit_badge_nft_claims(user_id,created_at DESC);

ALTER TABLE public.fixit_badge_nft_claims ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "members read own badge NFT claims" ON public.fixit_badge_nft_claims;
CREATE POLICY "members read own badge NFT claims"
  ON public.fixit_badge_nft_claims FOR SELECT TO authenticated
  USING (user_id=(SELECT auth.uid()));
REVOKE ALL ON TABLE public.fixit_badge_nft_claims FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON TABLE public.fixit_badge_nft_claims TO authenticated;
GRANT SELECT,INSERT,UPDATE ON TABLE public.fixit_badge_nft_claims TO service_role;

-- Metadata is public by design so NFT explorers can read its JSON; writes are
-- performed only by the service-role Edge Function.
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES ('fixit-badge-nft-metadata','fixit-badge-nft-metadata',true,65536,ARRAY['application/json'])
ON CONFLICT (id) DO UPDATE
SET public=true,file_size_limit=65536,allowed_mime_types=ARRAY['application/json'];
