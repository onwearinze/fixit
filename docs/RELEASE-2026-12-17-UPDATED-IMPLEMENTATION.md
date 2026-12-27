# FixIt 9ja — updated implementation package, 17 December 2026

> **Historical status note — 27 December 2026:** The migration and badge nomenclature
> statements below are a 17 December snapshot and have been superseded by later source
> and database updates. Use `SOURCE-BASELINE.txt` and `BADGE-PERMANENCE-IMPLEMENTATION.md`
> for current badge names and applied migration status.



## Source and safety

Built from the user-supplied 17 December source ZIP, with GitHub `main` verified at
`0723a7c8a07199e5de9832d035ed6e4c72db2bed`. Existing production features and the
outside-locality report-scope migration are retained. No live database changes,
GitHub pushes, or deployments were performed while preparing this package.

The production database records the 15 December participation/video/push migration
under version `20261215225117`. The source migration has been aligned to that applied
version to avoid replaying it. Do not apply that migration again.

## Included frontend work

- Added the public `/#completeguide` written manual with 29+ practical chapters,
  chapter search, expandable chapters, reading progress, and a mobile-friendly layout.
- Added an admin editor that publishes the Complete Guide through the existing
  `site_content` store. It does not require a frontend deployment to update content.
- Preserved the existing `/#howitworks` Vimeo Video Guides page and its manager.
- Improved the existing interactive tour with a spotlight/highlight around the
  relevant page section while retaining its existing guide sequence, skip, back,
  next, finish and guide-picker controls.
- Reorganised admin tools into collapsible functional groups.
- Added an Admin Overview with secured aggregate metrics, gender totals, registration
  trends, report/poll/GovRep/volunteer/impact statistics, point totals, and WAT-based
  daily/weekly/monthly visit-reward activity counts. Demographic rows are aggregated
  in SQL; individual demographic records are not returned to the dashboard.
- Standardised reward badge names: Beginner, Contributor, Community Advocate,
  Change Maker, Community Champion and Community OG. Existing thresholds and the
  qualifying-points calculation remain unchanged.
- Kept civic poll and point-transfer eligibility based on existing locality rules.
  No biometric or NIN requirement is introduced.
- Added email announcement content editing, a confirmation-based Reset Sending
  cycle, versioned campaign delivery history, per-user cycle tracking, retryable
  known failures, and provider idempotency keys. Reset does not send emails.

## Pending Supabase migrations

Apply once, in timestamp order, after reviewing the SQL:

1. `20261217015500_fixit_community_badge_names.sql`
2. `20261217015600_fixit_admin_overview_aggregates.sql`
3. `20261217015700_fixit_email_announcement_cycles.sql`

These add badge label mapping, the AAL2-protected aggregate dashboard RPC, and
versioned email campaign state/audit/delivery records. They have not been applied
by this package-preparation process.

## Edge Function deployment

After applying the migrations, deploy the updated
`supabase/functions/announcement-broadcast/index.ts` function. It now reads the
current campaign version, supports `reset`, reads the published
`site_content` entry `service_announcement`, and tracks campaign deliveries. Keep
`RESEND_API_KEY`, `SUPABASE_URL`, and `SUPABASE_SERVICE_ROLE_KEY` configured as
server-side secrets only.

## Validation performed

- ZIP source integrity was checked before extraction.
- 27 TypeScript/TSX source files were parsed with the installed TypeScript compiler's
  transpilation parser: zero syntax diagnostics.
- Full `npm ci`, `npm run typecheck`, and production build could not be completed in
  this preparation environment because package installation timed out and left an
  incomplete `node_modules` directory. The clean baseline build previously passed
  on the user's Termux clone before these changes; the updated package must be
  dependency-installed and fully checked on the phone before pushing.
- The three new migration versions were checked against the production migration
  ledger and were not present there at inspection time.

## Important operational notes

- The daily/weekly/monthly active-visit metrics count unique members with a
  `daily_visit` reward ledger entry in the relevant `Africa/Lagos` period. They are
  a conservative measure of signed-in rewarded visits, not anonymous page views.
- Email deliveries with status `sending` are reserved to prevent concurrent duplicate
  sends. Failed sends are retryable; successful deliveries remain recorded by cycle.
- The existing production email campaign's successful December 13 deliveries are
  imported into cycle 1 so those members are not resent by default.
- This package is source-only. Do not deploy until the pending migrations and Edge
  Function are deployed and the updated frontend passes the full Termux build checks.
