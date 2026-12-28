# FixIt My Profile — Phase 5 and Badge NFTs — Phase 6

## Source baseline and scope

- Prepared from the supplied FixIt source archive and the accompanying `new-feature-ui.zip` asset pack.
- The live GitHub `main` branch was checked at `afa4d12c9ff6c91a18bf7f1d8b4e140e106aeec6` (Batch 4).
- Existing Batch 4 leaderboard files and migration are retained.
- Production Supabase migration applied: `20261228001540_fixit_profile_phase5_badge_nft_phase6`.
- Edge Function `mint-badge-nft` deployed to the `fixit` project as version 1 with JWT verification enabled.
- No GitHub push, feature unlock, or mainnet transaction was performed.

## Phase 5 — My Profile

- Profile identity and profile completeness remain at the top.
- Added a compact summary for points, Main Streak, Power Streak, and referrals.
- Added the requested three collapsible profile sections in order:
  1. Streaks — open by default, showing Main and Power Streaks together.
  2. Leaderboard — collapsed by default, retaining the national/state leaderboard component.
  3. My Profile (Account & Settings) — collapsed by default, retaining existing points, referrals, notifications, transfers, personal information, locality verification, push notifications, membership, security, sign-out and account deletion.
- Achievement badges follow the three sections.
- Added optional earned-badge avatar selection. The user's uploaded photo path is retained; the selected badge is stored separately in `profiles.avatar_badge`.
- The database RPC `set_my_badge_avatar(text)` permits only badges present in `community_badges_earned`. It does not award, change, or remove an earned badge.
- FixIt Token display follows the achievement/NFT area.

## Phase 6 — Badge NFTs (Solana Devnet only)

- Added a per-earned-badge Claim as NFT control and an NFT status panel directly below the badge collection.
- Wallet connection is not prompted while the feature is locked.
- Added the `mint-badge-nft` Edge Function using Metaplex Core (single-account Core NFT standard) on the fixed Solana Devnet RPC endpoint.
- Minting is server-signed by a dedicated Devnet-only signer. The connected member wallet is the NFT owner; the platform signer pays Devnet transaction costs.
- The Edge Function verifies the caller's Supabase JWT and a short-lived Ed25519 wallet message signature bound to the user's ID, badge, wallet, timestamp and one-time nonce; it then checks the administrator feature flag and permanent earned-badge record, reserves a unique claim, stores public metadata JSON in the `fixit-badge-nft-metadata` bucket, mints the Core Asset and records the transaction/asset address.
- A unique `(user_id, badge)` constraint prevents a member from claiming the same earned badge twice.
- No FixIt Token issuance, transfer, conversion, withdrawal, mainnet RPC, or wallet-based token transaction is implemented by this NFT feature.
- The admin feature flag `badge_nft_minting_enabled` is inserted as OFF and `implementation_ready=false`. This prevents an administrator from enabling it before deployment configuration is complete.

## Required deployment sequence

1. Review the source package and migration.
2. Apply the migration to the intended Supabase project only after review.
3. Deploy `supabase/functions/mint-badge-nft`.
4. Configure the Edge Function secret `FIXIT_NFT_SIGNER_SECRET` with a dedicated 64-byte JSON Solana keypair generated for Devnet only. Fund it with Devnet SOL. Never use a production wallet or mainnet key.
5. Confirm the metadata bucket is public-read and service-role-write only.
6. Test with an account that has a permanently earned badge and a Solana Devnet wallet.
7. After the function and secrets are confirmed, mark the feature implementation-ready:
   `UPDATE public.fixit_feature_flags SET implementation_ready = true WHERE key = 'badge_nft_minting_enabled';`
8. The administrator can then enable/disable the NFT feature from the existing AAL2-protected Rewards feature controls. The switch remains OFF until explicitly enabled.
9. Verify that minting is impossible while OFF, that unearned badges are rejected, that duplicate claims return the existing asset, and that each successful claim appears on Solana Devnet Explorer.

## Assets

The incoming asset pack was compared by SHA-256 against the existing `public/assets` tree. 36 exact matches were reused without copying or overwriting. Only six non-duplicate images were added under `public/assets/profile-ui/`. Existing badge artwork and all existing public assets were preserved.

## Mobile menu

The mobile sidebar now has vertical overflow scrolling, touch momentum scrolling, contained overscroll, safe-area bottom padding, and a close control. Existing navigation entries and destinations are retained.

## Production deployment record — 2026-12-28

- Supabase project: `fixit` (`ebfjtsswpxlgciozllsg`, eu-north-1).
- Migration `20261228001540_fixit_profile_phase5_badge_nft_phase6` is recorded in Supabase migration history.
- Edge Function `mint-badge-nft` is ACTIVE, version 1, with `verify_jwt=true`.
- Database verification passed: `profiles.avatar_badge` exists; `set_my_badge_avatar(text)` exists; `fixit_badge_nft_claims` exists with RLS enabled; metadata bucket exists and is public-read.
- `badge_nft_minting_enabled` is OFF and `implementation_ready=false`.
- `FIXIT_NFT_SIGNER_SECRET` has not been configured. No Devnet minting can occur. Generate and configure a dedicated Devnet-only signer, fund it with Devnet SOL, run acceptance tests, and only then mark implementation ready and enable the feature.
- The frontend now requires both `enabled=true` and `implementation_ready=true` before exposing wallet connection or minting actions.

## Verification status and limitations

- Source changes are packaged locally only; production has not been modified.
- The supplied source ZIP's `SOURCE-BASELINE.txt` still names `9803624...`; the live `main` branch is `afa4d12...`. The supplied ZIP already contains the Batch 4 leaderboard files, but the marker was stale. This package updates the marker to the verified live commit.
- The migration file is named to match the version recorded by the Supabase production migration ledger.
- The Edge Function and SQL migration require deployment to an isolated/test Supabase project for runtime verification. Do not enable the feature or test minting in production until those checks pass.
- Run `npm ci`, `npm run typecheck`, and `npm run build` in Termux or another Node environment before deployment. This preparation environment does not contain `node_modules` and has no network access to install dependencies.

## Acceptance checklist

### Phase 5
- Streaks is the first profile accordion and is open on first render.
- Main Streak and Power Streak appear together; their existing server-side values and rules are unchanged.
- Leaderboard is second and collapsed by default; both existing national and state leaderboard views remain available.
- My Profile (Account & Settings) is third and collapsed by default.
- Existing profile editing, photo upload/removal, points, referrals, public FixIt ID, point transfers, transfer history, notifications, locality verification, push settings, membership applications, sign-out preference, 2FA, withdrawal PIN, sign-out and account deletion remain available inside the existing profile area.
- Badge artwork and permanent badge thresholds are unchanged.
- Avatar selection lists only rows in `community_badges_earned`; an unearned badge is rejected by the database RPC.
- Selecting a badge avatar does not overwrite or delete the uploaded profile photo.
- The mobile navigation drawer scrolls vertically on short screens, preserves all existing destinations and closes from its close control.

### Phase 6
- `badge_nft_minting_enabled` starts disabled and not implementation-ready.
- While disabled, all Claim as NFT controls are disabled and no wallet connection or message-signing prompt is opened.
- After deployment readiness is marked true and an administrator enables the flag at AAL2, an earned badge can connect to a wallet and request a signed ownership proof.
- The Edge Function rejects invalid JWTs, invalid wallet addresses, stale signatures, mismatched signed messages, invalid signatures, unearned badges and disabled-feature requests.
- NFT creation is fixed to Solana Devnet and uses the dedicated server-side Devnet signer; no mainnet endpoint is accepted.
- Each user/badge pair can have only one minted NFT. A pending claim blocks automatic duplicate minting; pending claims left by interrupted transactions require administrator reconciliation before retry.
- The stored NFT metadata is publicly readable and the claim receipt is visible only to its owner.
- No token conversion, fungible token, withdrawal, or transfer capability is activated.
