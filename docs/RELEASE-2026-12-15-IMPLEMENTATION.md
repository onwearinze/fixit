# FixIt 9ja — implementation package, 15 December 2026

> **Historical status note — 27 December 2026:** Deployment and migration statuses in
> this 15 December report describe the state at that release. Use `SOURCE-BASELINE.txt`
> and the live Supabase migration ledger for current status; do not replay any migration
> marked as already applied there.



## Source basis

Built from the user-supplied `FixIt-Live-Backup-12-15-2026.zip`. The original archive passed `unzip -t` before modification. This package intentionally does not include `node_modules`, build output, credentials, or local `.env` files.

## Frontend and backend changes included

- Admin push announcement audience now combines the existing geographic scope with `Any`, `Verified`, or `Non-verified` locality status.
- Added the public `/#howitworks` video-guide page and admin video manager. Admins can add Vimeo player embed URLs, edit visibility, remove links, reorder videos, and configure grid/featured/list layouts, columns and tile size. Vimeo videos must permit embedding on `fixit9ja.org`; FixIt stores only metadata and embed URLs.
- Added a once-per-Nigeria-day GPS recheck for LGA-verified accounts. A fresh GPS fix with <=100m accuracy can upgrade a profile to community verification only when it matches the declared ward. The RPC never downgrades an existing LGA verification or opens a manual-review request on a failed match. The database enforces one attempt per user/day across devices.
- Explore Needs now prioritises reports eligible for the signed-in member, then falls back to other reports in the member's state, then reports from other states, with a contextual prompt to report a local need.
- Report submission distinguishes verified-locality reports from outside-locality reports. Outside reports require a specific community and are constrained to the user's verified state. Same-LGA outside reports require LGA-wide participation; another-LGA reports require state-wide participation.
- Outside-locality report support receives a 3x weight when the supporter is community-verified in the exact affected community; other eligible verified supporters receive weight 1. The weighted count also feeds the report priority calculation. Individual ballots remain private; only an aggregate weighted-support count is exposed.
- Reward summary now distinguishes unlocked and locked qualifying points. Unverified members retain daily/referral qualifying points but cannot use them, transfer points, or qualify for future token conversion until locality verification. The live transfer RPC already checks sender locality verification; the UI now reflects that rule and records a failed-transfer notification request.
- Added a private push-event queue and worker for manual verification decisions, successful point transfers, failed transfer attempts, new referrals and referral verification. The migration schedules the worker every minute using the existing `fixit_engagement_cron_token` vault secret and the Edge Function expects the existing `FIXIT_ENGAGEMENT_CRON_SECRET` secret plus existing VAPID secrets.
- Added the two production migration sources missing from the supplied archive: `20261213025350` and `20261213140920`, reconstructed from the current live catalog/function definitions. They are already applied in production and must not be replayed.

## Important deployment order

1. Run `npm ci`, `npm run typecheck`, and `npm run build` in the Termux checkout.
2. Push the source to GitHub `main` only after the checks pass.
3. Apply the new migration `20261215120000_fixit_participation_rewards_video_and_push_updates.sql` exactly once to production.
4. Deploy `push-campaign` from this package (for the verification filter) and deploy `process-push-events` with `verify_jwt=false`; its handler enforces the cron bearer secret itself.
5. Verify the `fixit-push-event-worker` cron job, required Edge Function secrets (`FIXIT_ENGAGEMENT_CRON_SECRET`, `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, optional `VAPID_SUBJECT`), and a real push test for each event category.

Do not run `supabase db push` or replay historical migrations. The production ledger already contains the older migrations; only the new `20261215120000` migration is pending from this package.

## Validation status

- ZIP integrity: passed.
- TypeScript/TSX syntax transpilation: passed for 25 source/function files.
- Full `npm run typecheck` and `npm run build`: not completed in this environment because dependency installation (`npm ci`) timed out and left incomplete `node_modules`. These checks must pass in Termux before pushing.
- Production migration and Edge Function deployment: not performed in this package-preparation step.
