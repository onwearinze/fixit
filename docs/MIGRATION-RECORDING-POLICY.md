# FixIt 9ja — Migration Recording Policy

The uploaded source ZIP is the authoritative implementation package for each batch.

Database-only operational migrations and one-off database activities that are absent from a supplied ZIP are not automatically treated as blockers and do not need to be reconstructed unless the current feature depends on them.

For every new application/schema change introduced by a feature batch:

1. Create and review the migration SQL in the source ZIP.
2. Apply that exact migration to the intended Supabase project.
3. Immediately record the identical migration file in GitHub `main`; do not leave an applied migration unrecorded in the repository.
4. Update the source ZIP to contain the same migration file.
5. Verify the Supabase migration ledger and GitHub file agree before proceeding to another batch.

Do not replay older database-specific activities simply to make historical migration filenames match. Preserve existing live schema and data unless a reviewed feature migration explicitly changes them.


## Batch 1 migration status

The Batch 1 migration is currently present in the updated source ZIP only:
`20261227101500_fixit_reward_integrity_streaks_daily_civic_tasks.sql`.

It has not been applied to Supabase and has not been pushed to GitHub `main`.
When deployment is authorised, apply this exact file to the FixIt project, then
immediately record the identical file on GitHub `main` and verify the Supabase
migration ledger and repository file. Do not apply a separately retyped SQL version.


## Batch 0 filename reconciliation

The production migration ledger records the permanent-badge migration as
`20261227094500_fixit_permanent_earned_badges`. The original GitHub source filename
used the `20261227091000` prefix. The Batch 1 source archive normalizes that filename
to `20261227094500` to match the already-applied ledger entry. This does not create a
new database migration and must not be replayed.
