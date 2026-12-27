# FixIt 9ja — Permanent Achievement Badges

**Batch:** Permanent badge records and badge artwork integration
**Migration:** `20261227094500_fixit_permanent_earned_badges.sql`
**Status:** Applied to the production FixIt Supabase project and present in its migration ledger. The Batch 1 source package normalizes the repository filename to the recorded ledger version; do not reapply this migration.

## Established badge nomenclature

The seven badge titles remain exactly:

1. Beginner — 1 qualifying point
2. Contributor — 1,000 qualifying points
3. Community Advocate — 10,000 qualifying points
4. Change Maker — 100,000 qualifying points
5. Community Champion — 1,000,000 qualifying points
6. Ruby — 10,000,000 qualifying points
7. Diamond — 10,000,000 qualifying points plus at least 30 daily state-wide #1 leaderboard appearances

`New Contributor` remains the existing no-badge placeholder for users who have not earned a badge. It is not an eighth badge.

## Data model and award rules

- `community_badges_earned` is the private, append-only earned-badge record.
- Each user can earn each tier once. Unique constraints prevent duplicate awards.
- Ordinary authenticated users can read only their own earned-badge records. They cannot insert, update or delete records.
- The existing `fixit_user_qualifying_points()` function remains the sole qualifying-points calculation.
- Only locality-verified users can newly earn point-based badges.
- Losing locality verification or later losing points does not delete or downgrade an earned badge.
- The public `community_badge_public` projection displays the highest badge ever earned.
- The legacy raw-ledger-sum trigger is removed so it cannot overwrite the qualifying-points badge projection.
- Diamond is not awarded from points alone. `community_badge_state_first_place_history` stores one verified state-wide #1 result per state per WAT calendar date. Only the service-role function `fixit_record_state_leaderboard_first_place()` can record a result. The leaderboard batch must call it only from trusted daily snapshot results.

## Artwork

The seven PNGs supplied in this conversation are copied unchanged to `public/assets/badges/`. Their original RGBA transparency, dimensions and image bytes are preserved.

The profile badge collection shows all seven tiers, visually distinguishing earned and locked badges. Public report cards show the image and exact title of the user's highest permanently earned badge. The artwork is not redrawn or replaced.

## Backfill limitation

The migration backfills all tiers supported by each currently verified user's existing qualifying-points total. The previous database stored only one recalculated public badge and did not retain an earned-badge history. Therefore, a badge that had been earned in the past but was already overwritten before this migration cannot be reliably reconstructed. The migration does not invent historical awards.

## Deployment order

1. Preserve the migration file under the exact recorded version `20261227094500` in GitHub `main` and the updated source ZIP.
2. Do not reapply it: Supabase already records this version as applied.
3. Verify the migration ledger, badge table RLS/grants, current badge projections and award behavior.
4. Deploy the matching frontend source and verify profile badge display.

Do not run this migration again through a manually copied SQL script. The filename normalization in the Batch 1 package is a source-control reconciliation, not a database migration.

## Acceptance checks for deployment

- An unverified account with points has no newly awarded badge.
- On successful locality verification, the existing qualifying-points total is evaluated immediately.
- Each qualifying threshold creates one record only; repeated ledger events cannot duplicate the same tier.
- A points reversal does not remove or downgrade any earned-badge row or the public highest-earned badge.
- An authenticated user can read their own earned badges but cannot read another user's private earned-badge history or insert/update/delete badge records.
- The service role has no direct table grants on the private evidence/history tables; trusted writes occur through the restricted security-definer award and first-place-recording functions.
- Thirty distinct recorded state-wide #1 dates plus at least 10,000,000 qualifying points awards Diamond; 29 appearances or points alone do not.
- A duplicate state/date or duplicate user/date leaderboard result does not add another Diamond appearance.
- Public report cards show only the highest earned badge image and exact badge title.
