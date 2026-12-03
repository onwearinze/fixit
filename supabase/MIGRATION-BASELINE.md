# FixIt production migration baseline — 3 December 2026

## Production state

The production Supabase project already contains a reconciled schema. Its migration ledger currently records these six versions:

| Version | Recorded migration |
|---|---|
| 20261203031134 | fixit_frontend_profile_avatar_and_site_content_permissions |
| 20261203165445 | account_deletion_anonymize_profile_references |
| 20261203165531 | include_share_token_in_needs_metrics_view |
| 20261203184545 | profile_gender_private_demographics |
| 20261203184607 | democratic_voting_polls_and_private_ballots |
| 20261203184613 | privacy_preserving_device_installation_guard |

The first three versions represent changes already present in production before this package was reconciled. Their original migration SQL was not available in the working package, so they are intentionally not reconstructed or replayed here. Their historical SQL snapshots are retained under `docs/migration-archive/` for audit/reference only; that archive also contains legacy files whose timestamps do not match production history.

## Active migration files

Only the three new migrations whose version IDs exactly match the production ledger are in `supabase/migrations/`:

- `20261203184545_profile_gender_private_demographics.sql`
- `20261203184607_democratic_voting_polls_and_private_ballots.sql`
- `20261203184613_privacy_preserving_device_installation_guard.sql`

The device-installation foreign key uses `ON DELETE CASCADE`, matching production. Deleting an account therefore releases its installation claim.

## Critical deployment warning

**Do not run `supabase db push`, `supabase migration up`, `supabase db reset`, or an automated migration deployment from this partial history.** The production ledger has three historical versions whose original SQL files are unavailable in this package. Reconstruct and verify the complete historical baseline, then compare local and remote migration lists before enabling automated schema deployment. Do not replay the archived SQL files.

For routine frontend deployment, no database migration command is required. The production schema already contains the reconciled tables and RPCs.
