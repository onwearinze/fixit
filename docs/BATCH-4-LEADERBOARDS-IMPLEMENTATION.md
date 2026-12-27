# Batch 4 — National and State Leaderboards

## Baseline

- Source ZIP commit: `9803624ee525beae997a17e32d0e90ab3702648d`.
- This is the live GitHub `main` commit used as the implementation baseline.
- Existing Main Streak, Power Streak, qualifying-points and permanent badge engines are retained.

## Ranking model

Only locality-verified profiles are eligible. Deleted and banned auth users are excluded.

Each daily snapshot calculates four independent descending component ranks:

1. Qualifying reward points, using the existing `public.fixit_user_qualifying_points()` source of truth.
2. Best Main Streak (`private.fixit_user_streaks.longest_streak`).
3. Best Power Streak (`private.fixit_user_streaks.longest_streak`).
4. Distinct WAT dates with qualifying Power activity (`report_vote`, `poll_vote`, `referral_registration`).

The four component positions are added without weighting. The lowest combined score is best. Equal component values share a component rank. Final overall ties are resolved by higher qualifying points, then the earliest recorded attainment of the same combined score and qualifying-points total, then masked public ID as a deterministic final fallback.

## Snapshot and Diamond evidence

- The migration creates private snapshot header and row tables; clients cannot read or write them directly.
- A database function builds immutable daily national and per-state snapshots.
- The scheduled run is 00:10 Africa/Lagos (23:10 UTC), and captures the previous completed WAT date.
- Each state snapshot's overall first-place row is passed to the existing service-role-only `fixit_record_state_leaderboard_first_place()` function.
- That existing function retains its duplicate protection and badge refresh behavior. Thirty distinct state-wide first-place dates remain the Diamond evidence requirement; this batch does not alter badge thresholds or permanence.
- The national first-place result does not count toward Diamond's state-wide appearances.

## Privacy and presentation

- A signed-in member must have verified locality to retrieve a leaderboard.
- National results are available to verified members. State results are restricted to the caller's own verified state.
- The top 100 are returned. If the caller is outside the top 100, their own position is returned separately.
- A member sees their own display name. Other members are represented by masked public FixIt IDs; email, UUID, locality, and profile details are not returned.
- The interface provides a distinct podium for the top three and a tab switch between National and the member's state.

## Files

- `supabase/migrations/20261227230000_fixit_national_state_leaderboards.sql`
- `src/components/Leaderboards.tsx`
- `src/App.tsx`
- `src/styles.css`

## Deployment and verification status

The migration was applied successfully to production Supabase and is recorded at ledger version `20261227214911`. Production verification confirmed the private snapshot tables, snapshot builder, authenticated leaderboard reader, access grants, and active daily cron (`23:10 UTC`, equivalent to `00:10 WAT`). No historical snapshots exist yet; no synthetic users or activity were inserted. The frontend build and live leaderboard display remain unverified. Run acceptance simulations only against an isolated test database; do not seed synthetic users or activity into production.

## Acceptance checks

- Component ranks are independently descending and ties share the same component rank.
- Composite score is the sum of all four component positions; lower is better.
- Overall ties use qualifying points, earliest attainment, then public ID fallback.
- National and state populations contain only verified, non-banned, non-deleted members.
- State results cannot be requested for a state other than the caller's verified state.
- Top 100 ordering and separately returned current-member position are correct.
- Other users' display names, emails, UUIDs and locality are not disclosed; public IDs are masked.
- A daily snapshot is immutable and a duplicate run for the same date does not rewrite it or add duplicate Diamond evidence.
- Exactly one state-wide first-place evidence row is recorded per state/date through the existing trusted function.
- Thirty distinct state-wide first-place dates plus the existing qualifying-points threshold continue to control Diamond eligibility.
- National first place does not count toward the Diamond state-wide requirement.
