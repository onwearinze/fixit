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
