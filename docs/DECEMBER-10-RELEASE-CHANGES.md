# FixIt 9ja — December 10 release changes

## Included
- Reworked About page into collapsible content sections. Existing `site_content` admin editing is retained; the new migration appends release-specific live/upcoming feature information to the existing About record without replacing existing administrator-authored copy.
- Added an Impact register with public project cards, project status, location, optional linked community report, public partner, budget/funds-raised fields, target date, evidence URLs and dated progress updates. Administrators with AAL2 can publish, update status/financial fields, add updates and delete projects. Existing community-report milestones and their updates are also surfaced in Impact.
- Generalised mock-election creation to support presidential, governorship, senatorial, House of Representatives, State Assembly, LGA chairmanship and other election types, with geographic scope validation. Existing presidential-election records remain supported.
- After a user has voted in a published poll, the ballot choices are hidden and a single recorded-vote notice is shown above the results area. Poll links are shareable and include the user's referral code when the referral summary RPC is available.
- Report-share links also append the current user's referral code when available.
- Expanded the Take a Tour guide to cover profile features, point transfers, referral tools, the future FixIt Token area, voting, report support/challenges and Government Representative claims. Added weekly locality reminders, monthly report reminders, contextual reminders for unparticipated local reports, skip and per-guide never-show-again controls. The footer remains the access point to replay the guide.
- Reorganised the footer, added WhatsApp contact at +234 802 121 1159 and added carefully qualified Solana-inspired co-branding.
- Added a Solana logo asset recoloured to FixIt's green/orange/lemon palette. It is decorative and does not imply that the website is currently deployed on-chain or that a token is issued.
- Explicitly excludes crime/corruption/security reporting, as requested for a future release.

## Required database migration
Apply `supabase/migrations/20261210010000_fixit_impact_election_and_content_upgrade.sql` to the connected production Supabase project after reviewing it. It adds the Impact register tables and policies, broadens the voting poll type constraint, adds election-level metadata, and appends content to the existing About record.

## Build verification
The source was checked for TypeScript/TSX transpilation syntax errors. A full `npm run typecheck` and production build could not be completed in this environment because the npm dependencies could not be installed (registry access timed out). Run `npm ci`, `npm run typecheck`, and `npm run build` in Termux before pushing. Do not push if either check fails.

## Important deployment sequence
1. Extract this ZIP into a fresh working directory based on the downloaded `main` source.
2. Apply the SQL migration to the correct Supabase production project.
3. Run `npm ci`, `npm run typecheck`, and `npm run build`.
4. Inspect the About editor, Impact admin form, public Impact page, all election types, poll share links, post-vote results state, tours, and WhatsApp footer.
5. Commit and push the complete source to GitHub `main` only after the checks pass.

The migration is not applied to Supabase by this ZIP or by the GitHub Pages deployment workflow.
