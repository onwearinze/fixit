# Batch 1 — Source and Validation Report

**Prepared:** 27 December 2026
**Repository:** `onwearinze/fixit`
**Live `main` commit checked:** `6054f0173d91f43e4f2a224b1dce4267823bbce7`
**Supabase project checked:** FixIt (`ebfjtsswpxlgciozllsg`)

## Live source baseline

The uploaded `fixit-main (2).zip` was checked against the current GitHub `main` source before implementation.

- The uploaded archive contained 267 files; the live GitHub tree contained 267 file blobs.
- GitHub history from the archive's recorded baseline commit to current `main` was reviewed.
- All paths changed in that history were checked against their GitHub blob hashes.
- The latest one-line change in `src/components/CommunityAccountability.tsx` is present in the uploaded ZIP.
- The Batch 1 work was built from the uploaded ZIP, not from a separate clone or an independently reconstructed source tree.

### Batch 0 migration filename reconciliation

The production Supabase migration ledger records `20261227094500_fixit_permanent_earned_badges`. The original GitHub filename used `20261227091000_fixit_permanent_earned_badges.sql`.

This package renames the source file to `20261227094500_fixit_permanent_earned_badges.sql` without changing its SQL content. The live badge tables, constraints and expected RPC signatures were checked. This is a source filename reconciliation only. **Do not reapply Batch 0.**

## Batch 1 contents

- Main Streak: existing five-point daily visit claim, unique per WAT date, no rollover or grace.
- Power Streak: separate daily activity streak from one-time report votes, poll ballots and successful referral registration.
- Independent milestone awards for Main and Power Streaks.
- Three random Daily Civic Tasks shared globally for each Africa/Lagos calendar date.
- Incremental task awards of 1, 2 and 3 points, for a maximum of 6 Daily Civic Task points per day.
- Server-side task evidence, WAT dates, idempotency and transaction-level concurrency controls.
- Private reward-ledger history with initial backfill and future insert/update/delete snapshots.
- AAL2-gated administrator audit view for ledger events, validated reward activity and task completions.
- One-time, irreversible support/challenge voting, with frontend warning and disabled repeat controls.
- New reward points contribute to qualifying badge points; they remain non-transferable under the existing report-based transfer rules.

The undefined generic “other platform activity” task is not selectable until its exact activity and validation rule are specified. Share-task records prove a successful share-sheet handoff or clipboard copy, not that an external recipient received or opened the link.

## Validation performed

- TSX syntax transpilation passed for `src/App.tsx`, `src/components/DailyCivicRewards.tsx` and `src/components/RewardsAdminControls.tsx`.
- Whitespace/diff checks passed for all changed and newly created source, migration and documentation files.
- SQL structural checks passed: balanced dollar-quote delimiters, expected function/trigger definitions, WAT timezone usage, AAL2 admin guard, no client-supplied points parameter and no trailing whitespace.
- Read-only Supabase preflight confirmed the referenced production tables/columns, `vote_type` enum and relevant existing RPC signatures.
- ZIP archive integrity passed. No `.env`, `node_modules` or `dist` directory is included.

## Not yet validated or deployed

- The Batch 1 SQL has **not** been executed against PostgreSQL or applied to Supabase.
- No Batch 1 GitHub commit or push has been made.
- A full TypeScript semantic check and Vite production build were not run because dependencies are not installed in this working package. TSX syntax transpilation is not a substitute for a full build.
- Production acceptance tests, including concurrency and account-deletion tests, remain to be run in a development Supabase project before production deployment.

## Deployment boundary

The Batch 1 migration is `20261227101500_fixit_reward_integrity_streaks_daily_civic_tasks.sql`. When deployment is authorised, apply this exact migration once, immediately record the identical file in GitHub `main`, verify the Supabase migration ledger, then deploy the matching frontend source. Do not reapply the Batch 0 badge migration.
