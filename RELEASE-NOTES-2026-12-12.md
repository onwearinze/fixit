# FixIt 9ja release update — 12 December 2026

Base: supplied live-source archive `FixIt-Live-Source-Fresh-2026-12-12.zip` (main/live source, commit `2774e7334d1acd78e12319cdcc6595392748425c`). This package is layered on that source; it is not a replacement branch snapshot.

## Implemented in this source package

1. Welcome push notification after a user explicitly enables push on a device. The welcome Edge Function sends a one-time thank-you and explains FixIt's purpose. It distinguishes users who still need locality verification, verified users who have not participated locally, and users who have already participated.
2. Push notifications for a newly verified report and newly published voting exercise. The admin action invokes the push campaign function after the database write succeeds. Recipients are selected by report/poll geographic scope and active push subscriptions.
3. Push-only admin announcements for national, state, LGA, and community audiences, with a confirmation prompt and recent delivery history. No email is sent by this workflow.
4. Account-wide administrator MFA gate. Admins must enrol and verify an authenticator before continuing into the application; the authenticator-disable control is hidden for admins. The separate MFA challenge/setup inside the admin workstation was removed; one account-wide gate is used. MFA remains optional for other roles.
5. Database-side AAL2 write guard on administrator mutations in the core administrative tables. This checks the signed JWT AAL claim at the database boundary, including writes performed through RPCs that touch guarded tables.
6. Referral qualification now depends on the referred account's current verified locality state, not on whether verification was automatic or manually approved. It also qualifies a referral created after the referred account was already verified, and backfills currently verified pending referrals. Awarding is idempotent.

## New/updated backend source

- `supabase/functions/welcome-push/index.ts`
- `supabase/functions/push-campaign/index.ts`
- `supabase/migrations/20261212110157_fixit_welcome_push_once.sql`
- `supabase/migrations/20261212112221_fixit_push_campaigns_and_delivery_history.sql`
- `supabase/migrations/20261212225412_fixit_referral_admin_mfa_and_push_events.sql`
- `supabase/config.toml`

## Required Supabase configuration

Existing VAPID secrets must be present: `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, and optionally `VAPID_SUBJECT`. The frontend build needs `VITE_VAPID_PUBLIC_KEY` in its environment. Both Edge Functions require JWT verification and use the project's `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` automatically.

Apply the new migrations in chronological order if they are not already present, then deploy `welcome-push` and `push-campaign`. Do not reapply migrations already recorded as applied. The push campaign function requires the caller to be an admin at AAL2.

## Validation status

- ZIP integrity and source-file presence: verified when packaged.
- `npm ci`: attempted but timed out because the package registry was not reachable from this build environment; offline retry confirmed required package tarballs are not cached.
- TypeScript check and Vite production build: not run successfully in this environment. Run them in Termux before pushing.
- Supabase migrations and Edge Functions: source included only; not deployed by this package operation.
- Live website and live database were not modified by this packaging operation.

## Additional reward update: daily visits and poll participation
- Successful poll ballots award 2 automatically qualifying FixIt points. The award is written in the same database transaction as the ballot and is protected by a per-poll/user idempotency key.
- Each authenticated user earns 5 automatically qualifying points on the first authenticated site opening per Africa/Lagos calendar day.
- Daily rewards are issued by `claim_daily_visit_points()` in the database. Repeated page loads, refreshes and retries on the same local day do not award extra points.
- The qualifying-points calculation includes both `poll_vote` and `daily_visit` ledger events, so these rewards contribute to qualifying totals and badge progression.
- Frontend calls the daily claim RPC when an authenticated profile becomes available; anonymous visitors do not earn points.
- Migration source: `supabase/migrations/20261212225422_fixit_daily_visit_qualifying_rewards.sql`.
