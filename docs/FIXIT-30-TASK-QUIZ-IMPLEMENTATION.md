# FixIt 30 Daily Civic Tasks + Civic Safety Quiz

## Scope
- Preserves the existing 18 task keys, points, streaks, task completion rows and ledger history.
- Adds 12 task keys, for 30 total.
- The new rotation anchor is set by the new migration to the next Africa/Lagos calendar date at migration execution time.
- Each 10-day cycle stores its own shuffled permutation of all 30 tasks. The 10 daily groups are consecutive triples, shared by every user. Each task appears exactly once in each cycle.
- Existing daily task sets are returned unchanged. No historical points or streaks are recalculated.
- Each task remains limited by the existing unique `(user_id, local_date, task_key)` completion key and the authoritative server completion function.

## New task keys
1. `open_impact_tracker`
2. `view_state_leaderboard`
3. `read_verified_report`
4. `read_report_status_history`
5. `filter_explore_category`
6. `read_poll_scope`
7. `view_voted_poll_results`
8. `ask_fix_question`
9. `read_privacy_policy`
10. `read_evidence_upload_guide`
11. `review_points_activity`
12. `civic_safety_quiz`

## Fair fallbacks
- No verified report: review the report-status/verification guide.
- No report exists for status-history review: read the report-status guide.
- No published poll: read the poll-scope guide.
- No poll ballot on the account: read the poll-results/privacy guide.
- No state eligibility: review the national leaderboard instead.
- No category results: the selected category's empty-state Explore results count as the fallback review.
- No Impact projects: review the Impact tracker summary/empty state.
- No points ledger activity: review the rewards summary.
- Civic Safety Quiz unavailable because fewer than three questions are published: the task remains unawarded; the user can retry when the quiz is available. No points are fabricated.

Fallback evidence is recorded server-side and is accepted only when the corresponding primary resource is absent. It completes the assigned task slot; it does not add a fourth task.

## Server validation
- The server derives the authenticated user and WAT date; no client completion boolean or points amount is accepted.
- Proof RPC verifies today's assigned task, checks the referenced report/poll/ballot where applicable, stores a private proof, and requires a minimum eight-second server-measured interval before completion.
- Quiz question selection, answer checking, score and pass/fail are server-side. The question payload never includes `correct_option`.
- A quiz attempt contains three questions. Pass threshold is 2/3. One second attempt is permitted per WAT date and its questions exclude all questions from the first attempt.
- Answer RPC requires the current question ID, preventing a repeated request from being applied to the next question.
- Quiz question, attempt and response tables are private, RLS-enabled and inaccessible directly to ordinary clients.
- Admin question RPCs require an admin account and AAL2. Published questions are not edited in place: an edit creates a new draft version so an active quiz attempt retains its original answer key. Published questions can be retired; in-progress attempts can finish.

## Question bank
`CIVIC-SAFETY-QUIZ-60-DRAFT-QUESTIONS.json` contains 60 questions, 12 in each of five topics. It is a review artifact only. The migration does not seed or publish these questions. An administrator must create/review and explicitly publish approved questions. At least six published questions are needed to support the initial attempt and a non-repeating retry.

## Rollout
1. Apply this new migration to Supabase after the source release is pushed. It is not automatically applied by the GitHub Pages workflow.
2. Review the 60-question JSON. Create and publish approved questions in Admin workspace > Rewards & referrals > Civic Safety Quiz. Publish at least six before the quiz task can be completed with a retry.
3. The migration's `effective_from` is the next WAT date at migration execution time. The new 30-task rotation starts then.
4. Verify the stored `effective_from` and cycle row before announcing the feature.

## Tests
Run `supabase/tests/fixit_30_task_rotation_quiz.sql` in a disposable test project after applying the migration. It checks WAT date alignment, 3 tasks/day, 30 unique tasks per 10-day cycle, persisted cycle order, private-table access and anonymous RPC denial. Additional authenticated end-to-end tests are listed in that SQL file's comments and must be completed with test accounts before production approval.

Run `npm ci`, `npm run typecheck`, `npm run build`; then test the task panel and quiz at 360px width on Android Chrome. The quiz layout uses a contained scrollable dialog and full-width answer choices.
