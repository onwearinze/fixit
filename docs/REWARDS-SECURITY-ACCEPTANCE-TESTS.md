# Rewards and administrator security — acceptance test plan

Run only in an isolated Supabase development project seeded with test users and reports.

## Qualifying-points matrix

| Report outcome | Contributor activity | Expected qualifying result |
|---|---|---|
| Under review | Reporter, supporters, challengers | 0 for all |
| Verified | Reporter receives support; users support/challenge | All net report-linked points qualify for each original contributor |
| Rejected | Reporter and supporters | 0 qualifying points |
| Rejected | Current challenger | 3 qualifying points (challenge point + upheld bonus) |
| Rejected | Legacy challenger/support switch recorded before Batch 1 | Existing reversal/provenance rules apply; new vote switching is rejected |
| Verified after rejection | Supporter with +3 and -3 reversal | 0 net support points |
| Verified after rejection | Original challenger with +1 and +2 bonus | 3 qualifying points |
| Status changes repeatedly | Any contributor | No duplicate award; current outcome drives qualification |

Also verify badges update when a report status changes and when ledger entries are inserted.

## Internal points transfers

- Disabled transfer flag rejects every request.
- Emergency stop rejects every request.
- Public-ID feature disabled rejects every request.
- Unverified sender is rejected.
- Unknown ID and self-transfer are rejected.
- Under-review points cannot be transferred.
- Rejected-report support points cannot be transferred.
- Rejected-report challenger points can be transferred only while the source user's current vote remains `challenge`.
- Reversal entries offset the original award before transfer eligibility is calculated.
- Insufficient balance is rejected.
- Same request UUID submitted repeatedly creates exactly one transfer.
- Concurrent transfers cannot overspend either account.
- Transferred points preserve source report and original contributor through multiple transfers.
- Sender and recipient see matching transfer references and counterparty public IDs.
- Account deletion/anonymisation does not leak private identifiers in transfer history.

## User PIN

- Unverified email cannot set a PIN.
- Authentication older than 10 minutes cannot set/reset a PIN.
- Valid matching four-digit PIN is stored only as a bcrypt hash.
- Mismatched PIN and non-four-digit input are rejected.
- Correct PIN verifies and resets failed-attempt count.
- Five incorrect attempts trigger a 15-minute lockout.
- A PIN reset requires recent authentication.
- No PIN value appears in logs, audit rows or database-readable fields.
- Confirm no withdrawal operation is enabled by this release.

## Administrator MFA and feature switches

- Admin without verified TOTP cannot access the admin workspace.
- Admin with enrolled TOTP must complete a challenge to obtain AAL2.
- AAL1 is denied by admin feature-switch RPC and admin RLS branches.
- AAL2 admin can use authorised admin controls.
- Verifier/moderator permissions remain limited to their existing scope.
- Admin session dropping to AAL1 is denied by the backend.
- Feature changes record actor, switch key, old value, new value and timestamp.
- Not-ready feature cannot be enabled.
- Solana-related controls cannot be enabled in this release.
- Emergency stop blocks transfers even when the transfer switch is ON.
- Test the break-glass MFA recovery procedure separately; do not permit self-service disabling of mandatory admin MFA.

## Release checks

- `npm ci`
- `npm run typecheck`
- `npm run build`
- SQL migration application and catalog review in isolated development Supabase
- RLS, grants, function execution permissions and storage policy review
- `git diff --check`


## Batch 1 — Main Streak, Power Streak and Daily Civic Tasks

Run these checks in an isolated Supabase development project. Do not use production users for replay or concurrency tests.

### WAT calendar and Main Streak

- Set database session timezone to UTC and verify all reward dates still use `Africa/Lagos`.
- Verify a daily claim immediately before and after 00:00 WAT resolves to the correct WAT date.
- First daily claim awards exactly five points and creates one `fixit_daily_main_claims` row.
- Repeat the same claim in the same WAT day; it returns `awarded=false` and awards zero additional points.
- Send concurrent claim requests for one user; exactly one five-point ledger row and one Main Streak day are recorded.
- A claim on consecutive WAT dates increments Main Streak by one.
- A missed WAT date resets the next claim to day one; there is no grace, freeze or repair path.
- Verify milestones 7/14/30/60/90 award 20/45/100/200/300 points; every additional 30 days after day 90 awards 100; day 365 adds 365.
- Verify Main Streak milestones can be earned again only after a new streak cycle begins.
- Verify Main Streak milestone rewards are separate from the existing five-point daily claim and from Daily Civic Tasks.

### Power Streak activity validation

- A committed `need_votes` insert for support or challenge creates one Power Streak activity.
- A second vote on the same report is rejected.
- Switching support to challenge or challenge to support is rejected and creates no reversal/switch reward.
- A legitimate support vote later reversed because its report is rejected still counts as a Power Streak activity; only user-initiated vote switches are excluded.
- A committed `voting_ballots` insert for an active poll creates one Power Streak activity.
- A duplicate ballot for the same poll/user remains rejected.
- A committed referral registration with a referred user creates one Power Streak activity for the referrer.
- Multiple qualifying actions on one WAT date increment Power Streak only once.
- A report submission alone does not increment Power Streak.
- Report sharing and poll sharing do not increment Power Streak.
- A missing WAT date resets Power Streak on the next qualifying activity.
- Main and Power Streak milestones pay independently.

### Daily Civic Tasks

- The first authenticated request for a WAT date creates exactly three globally shared task keys.
- Two different users requesting progress on the same date receive the same three task keys in the same order.
- The task set remains stable for the date and changes only on the next WAT date.
- Report-vote/share task types are not selected when no eligible report or published poll is available.
- A task not in the selected set cannot be completed.
- Referral registration is credited to the referrer only when a referral row with a registered referred user exists for that WAT date.
- Support/challenge task completion requires a committed one-time `need_votes` row for that date.
- Share-report task requires a shareable report and a recorded successful native share-sheet handoff or clipboard copy.
- Share-poll task requires a published, shareable poll and a recorded successful native share-sheet handoff or clipboard copy.
- Main Streak maintenance requires the Main Streak to continue from the prior WAT day.
- Power Streak maintenance requires the Power Streak to continue from the prior WAT day.
- Referred-user locality-verification task requires a referred user's server-recorded transition to locality-verified status on that WAT date.
- The generic “other platform activity” item is not selectable until a specific activity and server-side validation rule are defined.
- First completed task awards 1 point; second awards 2 additional points; third awards 3 additional points; the total is exactly six.
- Simultaneous completion requests serialize per user/WAT date and cannot exceed six task points.
- Daily Civic Task points are separate from the five-point Main Streak claim.

### Ledger, audit and permissions

- Existing `community_points_ledger` remains the source of truth for points balance and qualifying points.
- Every new task/streak award has a stable idempotency key.
- Private reward-history backfill captures the existing ledger once; future inserts, updates and deletes create new history events.
- Authenticated and anonymous clients cannot select, insert, update or delete private reward tables.
- Account deletion anonymises reward-history user identifiers without blocking deletion.
- Only an AAL2 administrator can call `get_fixit_reward_admin_audit`.
- Feature-switch changes appear in `fixit_admin_audit_log`.
- Main Streak, Power Streak and Daily Civic Task feature switches can be toggled only through the existing AAL2-protected admin RPC.
- Existing reward summary, qualifying badge refresh, referral qualification, report status rewards and points-transfer checks remain unchanged apart from the new qualifying reward event types.
- New streak/task points contribute to qualifying badge points but remain non-transferable under the current report-based transfer rules.

### Batch 3 — 8 pm WAT streak reminder

- Confirm the existing `fixit-daily-reward-claim-reminder` cron remains active at `0 19 * * *` (20:00 Africa/Lagos).
- With both requirements complete for the WAT date, the reminder audience RPC returns no row for that user.
- With only the Main daily claim outstanding, the reminder says to claim five daily points and does not ask for a Power Streak action.
- With only Power Streak activity outstanding, the reminder asks for at least one qualifying civic action and does not ask the user to claim Main points.
- With both outstanding, one message contains both requirements.
- When yesterday was the last activity date, the message says to continue the existing streak and uses the server-reported streak length.
- When the last activity date is older than yesterday, the message says to start a new streak; it must not claim that a broken streak can be repaired or frozen.
- When Power Streak is disabled, no Power requirement is returned or mentioned. The daily five-point claim reminder remains available independently.
- Push delivery is attempted first; email fallback is used only when no push delivery succeeds.
- The delivery row stores the WAT date and exact outstanding requirements in `reminder_context`.
- A second invocation on the same WAT date cannot create a second delivery reservation for the same user.
- The service-only audience RPC is executable by `service_role` and denied to `anon` and `authenticated`.
- The existing streak integration acceptance tests (consecutive days, missed day, rebuilt cycle, independent streaks, milestone crossings, and duplicate qualifying activity) are run against a disposable test database, never by inserting synthetic data into production.

### Batch 4 — National and state leaderboards

Run all snapshot-generation and authorization tests against an isolated Supabase test database before production rollout.

- Only locality-verified profiles with active, non-banned, non-deleted auth users appear in either leaderboard.
- National snapshot includes all eligible states; each state snapshot contains only eligible members whose verified profile state matches that state.
- Points ranking uses `fixit_user_qualifying_points()`; it must not recalculate qualifying points in frontend code.
- Best Main and Power streak metrics use the server-maintained `longest_streak` values.
- Power-activity days count distinct WAT dates for `report_vote`, `poll_vote` and `referral_registration` events only.
- Each component is ranked descending; equal metric values share the same component rank.
- Composite score equals the sum of the four component ranks, with no weighting; lower is better.
- Overall ties resolve by higher qualifying points, then earliest recorded attainment of the same score and points total, then public ID as a deterministic fallback.
- A daily snapshot is immutable; rerunning for the same date must not rewrite it or duplicate first-place evidence.
- The daily cron runs at 23:10 UTC / 00:10 WAT and snapshots the previous completed WAT date.
- The state-wide overall #1 is recorded using `fixit_record_state_leaderboard_first_place()` exactly once per state/date. National #1 does not count toward Diamond.
- The existing Diamond threshold and permanent badge rules remain unchanged.
- `get_fixit_leaderboard` rejects unauthenticated users, unverified users and attempts to request a state other than the caller's verified state.
- Returned top 100 rows mask every other member's public ID; only the caller sees their own display name. No email, UUID or locality fields are returned.
- A caller ranked below 100 receives their own position separately; their own row remains correctly labelled if already in the top 100.
- Verify top-three podium, empty state, loading/error state, mobile horizontal table scrolling and dark theme.
