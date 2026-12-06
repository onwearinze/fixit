# Production migration source recovery — 5 December 2026

This package is based on the already-deployed FixIt 9ja application. It restores the seven migration sources identified as missing from the repository snapshot by consulting the live production migration ledger.

## Seventh source recovered

`supabase/migrations/20261204222437_community_accountability_points_notifications_admin.sql`

The SQL was exported from the production row in `supabase_migrations.schema_migrations` for version `20261204222437`, migration name `community_accountability_points_notifications_admin`. The file is the ledger's `statements` array joined with two newline characters. Its byte length is 18,772 and its MD5 is `b204dc2d9b8bab2a5b5ef1db727d727b`, matching a separate checksum query against the production ledger. This verifies the file against the SQL text retained in the live migration ledger; it does not claim byte-for-byte recovery of the original local file submitted to Supabase, because the ledger stores statements rather than the original file bytes.

The source defines the community points ledger, notifications, report status history, admin security alerts, community reputation view and badge function, voting/points RPCs, notification functions and triggers, duplicate-report lookup, GovRep reapplication guard, and locality/GovRep decision notifications. It ends by making existing challenge reasons private.

## Other six ledger-derived sources

The six additional files in `supabase/migrations/` were reconstructed from production ledger statements and normalized for readability. They are ledger-derived recovery references, not certified byte-for-byte copies of original local migration files. Their details are recorded in the files themselves and in the 4 December recovery note.

## Production safety

All seven migration versions are already recorded as applied in the live production database. These files restore repository history only. **Do not run `supabase db push`, `supabase migration up`, `supabase db reset`, or any command that replays them against production.** No SQL was executed as part of this source-recovery operation.

The live application remains deployed at `https://fixit9ja.org`. This recovery does not create a new deployment, alter production data, or apply database changes.


## 5 December public badge / RLS hardening source

The migration `20261205004836_fixit_public_badge_privacy_and_rls_hardening.sql` has also been restored from the live ledger. Its source is the retained `statements` array joined with two newlines; the recovered file is 7,263 bytes with MD5 `588d3fc1a27ec69085bf4040752bdeb2`. This is a checksum match to the production ledger export, not the original local file bytes.
