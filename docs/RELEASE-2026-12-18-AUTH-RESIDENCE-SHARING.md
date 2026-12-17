# FixIt 9ja — 18 December 2026 Auth, Locality and Sharing Update

## Frontend changes

- The `?auth=login` return link checks the persisted Supabase session before opening the sign-in modal. Authenticated sessions close any stale auth modal.
- Device-installation verification no longer signs a member out for a temporary network or service failure. Only the explicit existing-installation/account conflict retains the forced sign-out safeguard. Device verification retries when connectivity returns.
- Email/password sign-in, registration and password recovery now include independent reveal/conceal controls for password fields.
- Email registration and Google-auth profile completion explain that the declared locality must be the member's current residence. A hometown is appropriate only when the member currently lives there or is physically there and completes verification before leaving.
- The profile-edit action displays the 180-day warning before opening the editor. The backend enforces the cooldown and clears locality verification on a successful profile change, even if the changed field is only the display name.
- Locality verification first attempts the GPS boundary check without asking for a manual explanation. The explanation prompt appears only when GPS cannot be captured or automatic verification cannot establish the declared locality. The prompt includes a truthful example.
- Added a website-wide 1200×630 social preview banner and Open Graph/Twitter metadata for WhatsApp, Facebook, X, LinkedIn and other compatible link-preview crawlers.

## Database changes applied to the live `fixit` project

- Added a private, RLS-protected deleted-account email retention table. The email is retained for seven days; an automatic cron cleanup removes expired rows (the job runs every minute).
- An `auth.users` deletion trigger captures the normalised email and provider before deletion.
- An `auth.users` insert trigger rejects email or Google account creation while that email is within the seven-day deletion window. The UI presents the requested short provider-specific message.
- Deleting a referred account marks its referral as revoked/lost and adds an idempotent `-3` `referral_revoked` ledger entry for the referrer. Pending referrals are marked lost without a points reversal.
- `update_my_profile` enforces the 180-day edit limit and clears `locality_verified` plus `locality_verification_level` after an actual profile change.
- `submit_locality_location_request` returns `manual_explanation_required` without creating a request when automatic verification fails and no explanation was supplied. A successful GPS match is recorded without a manual prompt.

## Deployment and verification

The live Supabase project is `fixit` (`ebfjtsswpxlgciozllsg`). The migration was applied directly and recorded in `supabase_migrations.schema_migrations` as `20261217200000 / fixit_auth_referral_deletion_safeguards`.

Frontend build verification must be run after installing dependencies in the Termux working copy (`npm ci`, `npm run typecheck`, `npm run build`). This environment did not have a complete `node_modules` installation, so a complete local Vite build was not available here.
