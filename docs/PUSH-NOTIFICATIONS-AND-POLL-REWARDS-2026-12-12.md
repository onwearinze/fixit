# FixIt push notifications and poll rewards — 12 December 2026

## Included
- A separate `push-campaign` Edge Function for verified report alerts, published poll alerts and push-only admin announcements.
- Admin announcement composer with national, state, LGA and community targeting, plus recent announcement delivery counts.
- Report verification and poll publication frontend hooks that request the corresponding campaign.
- One-time welcome push invocation after a user enables push notifications.
- Two automatically-qualified points for each successfully cast poll ballot. No points are awarded for receiving a vote. Ledger idempotency prevents duplicate awards.
- Delivery campaign and per-subscription history tables.

## Backend deployment status
The database migrations and Edge Functions have already been applied to the connected Supabase production project during this work. The live website frontend has not been changed. Do not reapply migrations blindly; Supabase migration history already contains the matching migration names.

## Frontend release
1. Extract this ZIP over a clean copy of the current `main` branch source.
2. Run `npm ci`.
3. Run `npm run typecheck && npm run build`.
4. Inspect the Admin workspace using an admin account after completing authenticator verification (AAL2).
5. Test push enablement on a device with browser notifications permitted.
6. Test a verified report and an open/scheduled poll with subscribed test accounts in matching and non-matching localities.
7. Test announcement targeting at each geographic level with test subscriptions before sending a real national announcement.
8. Push the validated frontend to GitHub `main` to publish it.

## Operational notes
- The campaign Edge Function uses the existing `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY` and `VAPID_SUBJECT` secrets. Never place the private VAPID key in frontend variables or source control.
- Report alerts are scoped to the report's community when a community is present, otherwise to its LGA. The report author is excluded.
- Poll alerts follow the poll's national/state/LGA/community scope. A scheduled poll notification says when voting opens; a poll that has already closed is not announced.
- Announcements are push-only and target subscribed users in the selected geographic audience. National announcements can reach users who have not completed locality verification; geographic report/poll alerts require locality verification.
- A successful delivery means the push service accepted the notification, not proof that a person opened it.
- Poll participation awards 2 points after the ballot insert succeeds. Each user can cast one ballot per poll; the idempotency key is `poll-vote:<poll_id>:<user_id>`.
