# Batch 1 — Reward Integrity, Streaks and Daily Civic Tasks

## Scope

This batch builds on the uploaded FixIt source archive and the live `main` baseline. It preserves `community_points_ledger` as the sole points-balance source of truth. Browser state, local storage, client-supplied point values and client-supplied completion counts never award points.

The implementation adds:

- Server-side Main Streak and Power Streak tracking.
- One unique Main Streak claim per user per Africa/Lagos calendar day.
- A globally shared set of three randomly selected Daily Civic Tasks per WAT day.
- Server-side evidence checks before task completion and points are written.
- Incremental task rewards of 1, 2 and 3 points (1/3/6 total).
- A private reward-activity record, unique source/day constraints, and transaction-level per-user/day locking.
- A private reward-ledger history that snapshots existing ledger rows and records future inserts, updates and deletes.
- AAL2-gated administrator access to recent reward-ledger history.
- AAL2-protected feature switches for Main Streak, Power Streak and Daily Civic Tasks.
- An explicit one-time, irreversible report support/challenge vote rule.

## Main Streak

Main Streak is the existing automatic five-point daily claim. It remains five points and is separate from Daily Civic Task rewards.

- One claim per user per WAT date.
- A missed calendar day resets the next streak to day one.
- No grace period, freeze, manual repair or recovery.
- Milestones: 7 days = 20 points; 14 = 45; 30 = 100; 60 = 200; 90 = 300.
- Every additional 30 days after day 90 earns 100 points.
- Day 365 earns an additional 365 points.
- A new streak cycle can earn the milestones again after a reset.

The unique key in `community_points_ledger`, the new private daily-claim primary key `(user_id, local_date)`, and a transaction ensure that retries and simultaneous requests cannot award the daily five points twice.

## Power Streak

Power Streak is independent of Main Streak. A user needs at least one successful qualifying action on each consecutive WAT day:

- A one-time support or challenge vote on a report.
- A successful ballot in an active poll.
- A successful referral registration (a referral row linked to a registered user).

Multiple qualifying actions on the same day still count as one Power Streak day. Report submissions and sharing are explicitly excluded from Power Streak. Locality verification is not an additional Power Streak requirement; the underlying action's existing eligibility rules remain unchanged.

AFTER INSERT triggers record Power Streak activity in the same transaction as the qualifying report vote, poll ballot or referral row; the activity persists only if that transaction commits. The `cast_need_vote` RPC now rejects a second vote or an attempt to switch support to challenge (or vice versa) on the same report. Existing locality, geography, report-status, challenge-reason and poll eligibility checks are retained.

Power Streak uses the same milestone schedule as Main Streak. Both streaks pay separately.

## Daily Civic Tasks

The database creates one random task set per WAT date. Every user receives the same three tasks for that date; individual completion is validated and recorded per user.

The explicit task pool is:

1. Refer a friend who successfully registers using the referral system.
2. Support or challenge a report.
3. Share a community report.
4. Share a civic poll.
5. Maintain the Main Streak.
6. Maintain the Power Streak.
7. Get a referred user locality-verified.

The task set is randomly selected from actions available on the platform that day; report-vote/share tasks are excluded when no eligible report or published poll is available. The original phrase “other platform activity” was not defined as a specific verifiable action, so it is intentionally not included in the selectable pool. Main and Power streak maintenance are separate task keys; one cannot satisfy the other.

Task rewards are incremental: the first completed task awards 1 point, the second awards 2 more, and the third awards 3 more. The maximum is 6 points per WAT day. The daily five-point Main Streak claim is independent and does not count as one of the three tasks.

For share tasks, the server validates that the selected report/poll exists and is shareable, and records a completed native share-sheet handoff or successful clipboard copy initiated by the FixIt share flow. Browser sharing APIs cannot prove that a recipient received or opened the link; the implementation does not claim to verify external delivery.

## Integrity and concurrency controls

- All dates are calculated server-side using `Africa/Lagos`.
- The global task set is stored once per WAT date and protected by a primary key.
- Task completion is checked against server-side report votes, referrals, verified referral profiles, streak state, or recorded share actions.
- Task completion is unique per user/date/task.
- A transaction-level advisory lock serializes a user's task completions for a WAT date, preserving the 1/2/3 reward order under simultaneous requests.
- Every point award uses a deterministic idempotency key in `community_points_ledger`.
- Main and Power Streak activities have unique source/day records; multiple actions on one date cannot increment a streak more than once.
- Milestone awards are unique per user, streak type, streak cycle and milestone. The cycle start date permits a milestone to be earned again after a genuine reset.
- The private reward history captures the existing ledger at rollout and snapshots future ledger inserts, updates and deletes. Account deletion anonymises user identifiers in that private history.
- No client RPC accepts a point amount, streak count, task count or claimed completion total.

New streak/task points contribute to qualifying badge points but remain non-transferable under the current report-based transfer rules, just like existing daily-visit, referral and poll rewards.

## Existing data and rollout behavior

Current Main Streak length is initialized from existing `daily_visit` ledger records. Current Power Streak length is initialized from existing report-vote, poll-ballot and referral-registration records. Historical report votes with user-initiated vote-switch ledger evidence are excluded from the Power Streak backfill. A legitimate support vote later reversed because a report was rejected still counts as an activity day.

No historical milestone points are paid retroactively by this migration. Existing qualifying activity is carried forward as current/longest streak state; milestone payouts begin when a milestone is reached after rollout. This avoids a surprise bulk points credit during deployment.

Daily Civic Task completion history starts with this batch; the migration does not invent past task completions.

## Admin controls and audit

The existing Rewards Admin Controls screen discovers the three new feature flags from `fixit_feature_flags`. Each flag is marked implementation-ready and is enabled on first installation. The existing `set_fixit_feature_flag` RPC continues to require AAL2 and records flag changes in `fixit_admin_audit_log`.

The new `get_fixit_reward_admin_audit` RPC requires an authenticated administrator at AAL2 and returns a bounded recent view of the private reward-ledger history. Access is recorded in the existing admin audit log.

## Source changes

- `supabase/migrations/20261227101500_fixit_reward_integrity_streaks_daily_civic_tasks.sql`
- `src/components/DailyCivicRewards.tsx`
- `src/components/RewardsAdminControls.tsx`
- `src/App.tsx`
- `src/styles.css`
- `docs/REWARDS-SECURITY-ACCEPTANCE-TESTS.md`

## Acceptance tests before production deployment

1. Same-day repeated daily claim returns `awarded=false` after the first successful claim.
2. Simultaneous daily-claim requests produce exactly one five-point ledger row.
3. Main Streak increments once per WAT day; multiple app opens do not increment it again.
4. A missing WAT day resets Main Streak on the next claim.
5. Power Streak increments once per WAT day despite multiple support/challenge, poll or referral actions.
6. Report vote switching and duplicate report votes are rejected; no reversal or switch points are created.
7. A report submission alone does not increment Power Streak.
8. A report share or poll share does not increment Power Streak.
9. A successful active-poll ballot increments Power Streak once; a second ballot remains blocked by the existing unique poll/user constraint.
10. A successful referral registration increments the referrer's Power Streak once; the referred user's locality verification is a separate Daily Civic Task.
11. The three daily tasks are identical across users for the same WAT date and change only after midnight WAT.
12. A task cannot be completed unless it is one of the selected three and its server-side evidence exists.
13. Task rewards are 1, then 2, then 3 points; total task reward cannot exceed 6 points per user/day.
14. Repeated or simultaneous task-completion requests cannot duplicate a completion or ledger award.
15. Main and Power Streak milestones award separately and repeat only after a new streak cycle begins.
16. Day 365 adds 365 points; later 30-day milestones continue at 100 points.
17. The daily five-point Main Streak claim is not included in the Daily Civic Task reward total.
18. `community_points_ledger` remains the balance source of truth and new streak/task rewards contribute to qualifying points.
19. Private reward-history rows are not directly readable or writable by anon/authenticated clients; admin access requires AAL2.
20. Existing reward summary, referrals, voting, report status rewards, badges and points transfer behavior remain intact.

## Deployment state

This batch is prepared in the updated source ZIP only. The migration has **not** been applied to Supabase, and no GitHub commit or push has been made. Full PostgreSQL execution and production build validation remain required before deployment.
