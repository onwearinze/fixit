# Validation status and remaining work

## Corrected by this patch

- Friend start no longer assumes that the participant with the earliest `ready_at` is the creator. The session's `owner_id` is authoritative.
- Only the creator can invoke the start RPC.
- Friend challenge question selection deduplicates question IDs across annual usage records.
- Arena mount recovery calls the missed-attempt synchroniser and resume RPC.
- The frontend restores waiting sessions, active sessions, and result-only sessions after reload.
- The active question uses the server's remaining seconds.

## Still not release-certified

- Shared live friend-match round synchronisation and deterministic winner/forfeit behaviour under simultaneous requests.
- Rendering weekly/monthly/yearly totals and daily/weekly/monthly/yearly personal records in the UI.
- Exact-time missed-attempt scheduling for users who never reopen Arena after the window.
- SQL execution against staging, concurrency tests, two-account friend-match tests, and Supabase security/performance advisor review.
- Validation that the approved question bank has sufficient unused questions for all tracks and the annual no-repeat rule.

## Required staging tests

1. Start a friend challenge with owner readying before guest and with guest readying before owner; both orders must start successfully.
2. Attempt to start as the guest; it must be rejected.
3. Insert usage for the same question in two different years, then start a friend challenge; no question ID may appear twice in the selected array.
4. Reload an active Daily Challenge before the timer expires; the remaining time must continue, not reset.
5. Reload after the timer expires; the timed-out question must be recorded once and the next question must resume.
6. Reload at the final question after timeout; the result-only screen must appear and the attempt must be completed exactly once.
7. Reload a waiting friend challenge; it must restore the waiting state without starting a timer.
8. Open Arena after 9 pm WAT without a daily attempt; exactly one missed zero-score row must be recorded.
9. Verify no changes to civic tables, registration, locality verification, `main`, or production deployment.
