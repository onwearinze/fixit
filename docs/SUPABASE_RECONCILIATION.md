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
