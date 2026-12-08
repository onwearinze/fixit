# FixIt 9ja finishing touches — 6 December 2026

## Included frontend work
- Brand footer in official green with white links, orange slogan and Donate entry point.
- 80/15/5 neutral/green/warm-accent visual direction; no blue accents introduced.
- Own profile photo appears in the top-right avatar using a short-lived signed URL.
- Report cards show the first evidence image when available.
- Existing hash-based page URLs remain directly shareable; report share links continue using the stable report share token.
- National polls are surfaced on the homepage.
- Presidential candidate entries accept `Candidate name | Party name | Party logo URL`.
- Each verified participant receives a stable per-user randomized ballot order before voting; after voting the ballot is ordered by current vote totals.
- Voters receive aggregate results after the 20-ballot privacy threshold, with live refresh, vote counts, percentages and visual bars.
- Read notifications are excluded from the profile notification list; Mark all read removes them from the active list while retaining database records.
- Volunteer application panel and administrator review/revoke queue.
- Donate panel is present, but cryptocurrency address copy controls are intentionally not enabled until verified coin/network/address details are supplied.

## Production database work
See `supabase/MIGRATION-BASELINE.md`. All listed migrations are already applied to the live Supabase project. Do not replay them with `supabase db push`, `supabase migration up`, or `supabase db reset`.

## Deployment
GitHub Actions deploys on pushes to `main`. Validate the complete release with `npm ci`, `npm run typecheck`, and `npm run build` before merging/pushing the release to `main`. The user-provided archive is the working source baseline, reconciled with GitHub `main` commit `c404c165e88383db2dab2cc5ef340acf2db9cdd9`.


## Admin-managed donation information

Migration `20261206043000_fixit_admin_managed_donations.sql` creates an RLS-protected donation catalogue. Admins manage crypto, bank and other donation details from Admin Workspace. Public visitors can read active entries only. Apply this migration to Supabase before deploying the frontend. See `docs/RELEASE-DONATION-ADMIN.md`.
