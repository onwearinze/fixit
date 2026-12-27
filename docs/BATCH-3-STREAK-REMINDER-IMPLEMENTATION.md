# Batch 3 — Streak Reminder Completion Update

## Scope and baseline

This focused update builds on the uploaded FixIt source ZIP. It does not reimplement the deployed Main Streak or Power Streak engine. The existing server-side streak tables, milestone award function, reset rules, cycle-keyed repeat payouts, and 8 pm WAT cron schedule are retained.

The live `daily-reward-claim-reminder` Edge Function was deployed (version 5) but its source was absent from the uploaded ZIP. Its deployed source was recovered from the connected FixIt Supabase project and added to `supabase/functions/daily-reward-claim-reminder/index.ts` as the maintainable source baseline. The function now calls a service-role-only database RPC for its audience and reminder context.

## Behavior

The existing cron job remains `0 19 * * *` (19:00 UTC / 20:00 Africa/Lagos). No schedule change is required.

At invocation, the Edge Function obtains a server-derived audience snapshot for the current WAT date. The database identifies:

- Users who have not claimed the existing five daily points today (Main claim requirement).
- Users who have not recorded a qualifying Power Streak activity today, but only while Power Streak is enabled.
- Whether each outstanding requirement continues a streak from yesterday or starts a new streak after a missed day.

The reminder is then tailored to the outstanding requirement(s):

1. Main only: claim five daily points; preserve the current Main Streak if yesterday was the last activity, otherwise start a new Main Streak.
2. Power only: complete at least one qualifying civic action; preserve the current Power Streak if yesterday was the last activity, otherwise start a new Power Streak.
3. Both: communicate both requirements in one reminder.
4. Neither: no reminder is generated.

The Main daily five-point claim reminder remains active even if the Main Streak feature flag is disabled, because the underlying daily claim is independent of that feature flag. In that case the message does not claim that a Main Streak exists. Power Streak reminders respect the Power Streak feature flag.

Existing delivery behavior is retained: push is attempted first, and email is used when no push device successfully receives the reminder. Delivery reservation remains unique per user/WAT date, so a user receives at most one reminder delivery attempt per day. The delivery record now stores a `reminder_context` JSON snapshot for auditability.

## Database change

`supabase/migrations/20261227211109_fixit_streak_reminder_requirements.sql`:

- Adds `reminder_context` to `fixit_daily_reward_reminder_deliveries`.
- Adds `public.fixit_get_daily_streak_reminder_candidates()` as a `SECURITY DEFINER` function with an empty search path.
- Revokes execution from `PUBLIC`, `anon`, and `authenticated`; grants execution only to `service_role`.
- Returns only the data needed by the reminder service, including private email addresses. This RPC must never be exposed to normal client roles.
- Does not alter streak counts, milestone payouts, qualifying activity rules, or the existing cron job.

## Files changed

- `supabase/functions/_shared/streak-reminder-content.ts`
- `supabase/functions/daily-reward-claim-reminder/index.ts`
- `supabase/functions/daily-reward-claim-reminder/index.test.ts`
- `supabase/migrations/20261227211109_fixit_streak_reminder_requirements.sql`
- `supabase/config.toml`
- `docs/BATCH-3-STREAK-REMINDER-IMPLEMENTATION.md`
- `docs/REWARDS-SECURITY-ACCEPTANCE-TESTS.md`

## Tests added and remaining deployment tests

The Deno unit tests cover: no reminder after both requirements are complete; Main-only continuation; Main restart after a missed day; Power-only activity reminder; combined requirements; suppression of Power messaging when its feature is disabled; and preservation of the daily five-point reminder without falsely referring to a Main Streak when that feature is disabled.

The existing streak-engine acceptance matrix remains applicable and must be run against an isolated test database for consecutive days, missed days, rebuilt cycles, independent streaks, all milestone crossings, and duplicate qualifying activities. Do not create synthetic activity or milestone awards in the production database to simulate these cases.

The database migration was applied successfully to the connected FixIt Supabase project and is recorded by Supabase as version `20261227211109`. The candidate RPC was invoked successfully in a read-only count check. The existing cron job remains active at `0 19 * * *`. The updated Edge Function is deployed as version 5. Remaining validation: run the Deno tests and invoke it using the configured cron secret in a controlled test window. Confirm delivery records contain the correct `reminder_context`, duplicate daily runs are suppressed, and push/email copy matches each outstanding requirement.

## Deployment state

The database migration has been applied successfully to the connected FixIt Supabase project. Supabase assigned migration version `20261227211109`; the migration filename in this package matches that recorded version. The new `reminder_context` column and service-role-only candidate RPC are present, and the candidate RPC returned successfully during a read-only count check. The existing 8 pm WAT cron job remains active and unchanged. The updated Edge Function is deployed and active as version 5. No GitHub commit or push has been made yet.
