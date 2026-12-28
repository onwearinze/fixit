# FixIt 9ja implementation update — 28 December 2026

Source baseline: GitHub `main`, commit `356b4b977797073cdb95838181fb936d50a5a9de`.

## Included changes

- New leaderboard migration excludes `admin` profiles from future daily leaderboard snapshots. Existing historical snapshots are intentionally unchanged.
- Leaderboard explanation now describes the four equally weighted rank positions in plain language.
- Rejected reports are excluded from default homepage and Explore results. Selecting the explicit Rejected status filter can still display them.
- FixIt Token card layout is corrected for narrow mobile widths; referral reward labels and PIN actions receive safer wrapping; logged-out header spacing is improved.
- Unverified Explore users receive a direct “Verify my locality” action.
- Long report descriptions are shortened in feed cards with a “Read more” action opening the full report.
- Report challenge and manual locality explanations now use in-app modals with character validation instead of browser prompts.
- Poll result labels use correct singular/plural wording. Percentages and bars are withheld below 20 votes; the non-official-election notice remains visible; suppressed geographic/demographic groups are labelled “Hidden for privacy”.
- Report and poll dates use DD/MM/YYYY in the relevant public cards.
- Footer no longer claims “Powered by Solana” while FixIt is not deployed on-chain; WhatsApp contact readability is improved.
- Starter guide terminology now uses Ruby and Diamond and explains that saving a profile edit clears locality verification.
- Fix AI user-facing report-count responses no longer expose the internal “Manual 2 snapshot” label.
- Seasonal themes already switch off at their configured end times and the existing cleanup schedule remains in place; no new theme records or live data were changed.
- New security migration removes anonymous public reads from `public.referrals` and revokes public/authenticated execution of the seasonal cleanup SECURITY DEFINER function. The existing staff-only referrals policy remains in place.

## Security review notes

A live Supabase security-advisor review identified multiple SECURITY DEFINER functions callable by authenticated users and a smaller number callable by anon. SECURITY DEFINER alone is not proof of a vulnerability: several are intentional user-facing RPCs and contain caller/role checks. They were not blanket-revoked because doing so could break voting, reward claims, verification, referrals and account workflows.

The advisor also reported RLS-enabled tables without policies. Many are in the non-exposed `private` schema or internal tables intended for service-role access; those findings require checking grants and schema exposure before changing them.

The `public.referrals` anonymous read policy was confirmed to expose referral metadata and has been addressed by a new migration. The seasonal cleanup function was confirmed to delete scheduled theme records and was callable by anon/authenticated users; execution is now restricted by a new migration.

Reward-farming, GPS spoofing, EXIF stripping, rate limits and backup restoration require controlled test accounts and a restore drill. No live user points, ballots, reports, profile records or historical leaderboard snapshots were changed by this source update.

## Validation

TypeScript/TSX syntax transpilation completed for 47 source files with zero syntax diagnostics. A full `npm run build` / semantic typecheck could not be completed in this environment because dependency installation timed out and left an incomplete `node_modules` directory. Run `npm ci` followed by `npm run typecheck` and `npm run build` in Termux before pushing.

## Migrations included

- `20261228210433_exclude_admins_from_fixit_leaderboards.sql`
- `20261228210437_restrict_referral_reads_and_seasonal_cleanup.sql`

Both migrations were applied to Supabase and verified on 28 December 2026. Their filenames in this archive use the exact versions recorded in `supabase_migrations.schema_migrations`. No previously applied migration was edited.
