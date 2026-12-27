> **Current source check — 27 December 2026:** GitHub `main` was verified at
> `6054f0173d91f43e4f2a224b1dce4267823bbce7`. The live Supabase ledger records
> `20261227094500_fixit_permanent_earned_badges`; the original source filename used
> `20261227091000`. The Batch 1 source package normalizes the file to the recorded
> `20261227094500` version. This is a source filename reconciliation only. The Batch 0
> migration is already applied and must not be run again. Older ledger counts and
> migration notes below are historical snapshots.
>
> **Policy update — 27 December 2026:** This file contains historical reconciliation notes. Older database-only activities absent from a source ZIP are not automatically blockers and must not be replayed just to match filenames. For every new feature migration, include the SQL in the source ZIP, apply that exact migration, and immediately record the identical file on GitHub `main`. See `docs/MIGRATION-RECORDING-POLICY.md`. This policy note supersedes any older workflow wording below.

# FixIt 9ja — Supabase source reconciliation

Project reference: `ebfjtsswpxlgciozllsg`
Reconciliation basis: live Supabase migration ledger, live PostgreSQL catalog,
live RLS policies and ACLs, and the three currently deployed Edge Function sources.

## Migration ledger

The live Supabase migration ledger contains 45 entries. The project archive previously
contained 44 SQL files under `supabase/migrations/`.

Two live ledger entries were absent from the archive:
- `20261206033424_fixit_admin_managed_donations`
- `20261206033432_fixit_donation_table_least_privilege_grants`

The archive also contained:
- `20261206043000_fixit_admin_managed_donations.sql`

The two absent files have been reconstructed from the live database catalog: table
columns, defaults, constraints, foreign keys, indexes, RLS state, policies and effective
table ACLs. Their SQL is a reproducible snapshot of the live state, not a recovery of
the exact historical SQL bytes. The original historical SQL could not be fetched from
the repository during this reconciliation.

The `20261206043000` migration is retained as a separate source migration. Its
`donation_methods` table and policies exist in the live database, but that version is
not present in the live migration ledger. It is therefore an untracked schema change
in migration-history terms. The migration is idempotent (`CREATE TABLE IF NOT EXISTS`
and drop/recreate policies), but it should be reconciled with the team's migration
workflow before running `supabase db push`.

## Live donation schema verified

`public.donations`:
- `id uuid` primary key, `gen_random_uuid()` default
- `intervention_id uuid` references `public.interventions(id)`
- `donor_id uuid` references `public.profiles(id) ON DELETE SET NULL`
- `donor_name text`
- `amount_ngn numeric(16,2)` not null, positive check
- `payment_reference text`, unique
- `payment_status text`, default `pending`, allowed values pending/confirmed/failed/refunded
- `is_anonymous boolean`, default false
- `created_at timestamptz`, default now()
- RLS enabled
- Policies: public read of confirmed non-anonymous donations; staff-only management
- Unique index on payment_reference and primary-key index

`public.donation_methods`:
- RLS enabled
- Public read policy for active methods
- Admin management policy
- The live catalog's effective ACL grants SELECT to anon and SELECT/INSERT/UPDATE/DELETE
  to authenticated; service_role retains its administrative privileges.

## Deployed Edge Functions included

- `delete-account` — live version 5
- `engagement-emails` — live version 11
- `engagement-email-test` — live version 6

No Edge Function was deployed or changed during this archive reconciliation.

## Production safety

No production migration was applied, no table data was modified, and no production
Edge Function was deployed as part of this reconciliation.

## Validation limits

The archive integrity is checked and migration filenames are compared to the live
ledger. A successful local frontend build/typecheck has not been established in this
environment; dependency installation previously timed out. Do not treat this note as
a claim that a fresh production build passed.

## 15 December 2026 — source archive reconciliation and pending implementation

The 15 December user-supplied source archive is the frontend baseline for the current
implementation package. Its unchanged `EmailAnnouncementAdmin` blob matches the
current GitHub `main` source checked at commit
`8003dd1e1dff93a9f92bca3188e176ad44f006ec`.

Two production migrations already present in the live ledger were absent from the
uploaded archive and have been restored as source-history snapshots:

- `20261213025350_allow_fixit_service_announcement_email_type.sql`
- `20261213140920_guard_badge_refresh_during_account_deletion.sql`

They reflect the current production constraint/function definitions and are already
applied. Do not replay them.

The new migration `20261215120000_fixit_participation_rewards_video_and_push_updates.sql`
is pending and must be applied once after the matching frontend source reaches `main`.
It adds admin-managed Vimeo guide metadata/settings, push audience verification filters,
LGA-to-community daily recheck tracking, locked reward summary fields, state-wide report
participation, weighted support aggregates, and an automatic push-event queue. The
matching `process-push-events` Edge Function must be deployed after the migration.

The source package was not deployed to GitHub or Supabase during preparation. Full
`npm run typecheck` and `npm run build` remain unverified here because `npm ci` timed out;
run both successfully in Termux before pushing.
