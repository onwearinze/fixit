# FixIt Arena implementation status — corrected review draft

## Product rules represented

- Three tracks: Art, Science and Hybrid.
- Art: 5 Art + 5 History + 5 Current Affairs. Science: 5 Science + 5 History + 5 Current Affairs. Hybrid: 5 Art + 5 Science + 5 shared History/Current Affairs.
- Daily Challenge: 15 questions, available to start from 6:00 PM to 9:00 PM WAT. A session started in that window can continue after 9:00 PM. Each question has a 50-second server-validated timer; a timeout is zero and advances.
- One Daily Challenge attempt per user per WAT calendar day. The track's daily set is shared, while the order is shuffled per participant.
- Friend matches: 15, 25 or 50 questions. Both participants must accept and confirm readiness before the match starts. Art and Science can match only their own track; Hybrid can match either and the pool follows the non-Hybrid player's track.
- Friend scores are excluded from the daily leaderboard aggregation.
- National and State Arena leaderboard scopes; score is primary and elapsed time is the tie-breaker.

## Corrections in this revision

- Removed direct authenticated writes to Arena tables. Client writes to score, answer count, question index, readiness, timer and forfeiture state are now intended to occur only through authenticated RPC functions.
- Restricted direct table reads and removed broad session visibility that could expose waiting invite codes. Session reads are limited to the owner or a participant.
- Added explicit auth checks to privileged RPC paths and revoked function execution from `PUBLIC` and `anon`, granting it only to `authenticated`.
- Friend acceptance is serialised by locking the waiting session and enforces exactly two participants; self-acceptance is rejected.
- Participant track is snapshotted in the session, preventing later membership changes from altering match category selection.
- Server timeout validation requires the full 50 seconds. Friend clients poll status during play; a stale heartbeat over 15 seconds triggers forfeiture, while a player who has already answered all questions is not treated as offline.
- Explicit cancellation closes the friend session as forfeited and identifies the remaining player as winner.

## Not yet verified — do not treat as production-ready

1. The migration has not been executed against a local or production Supabase database. SQL syntax, grants, RLS interactions and function behaviour still require execution tests and Supabase security advisors.
2. The current environment had no Supabase CLI or PostgreSQL client available. This revision has not been database-compiled or tested against the live schema.
3. The React/TypeScript build has not been run in this environment. Run `npm ci`, `npm run typecheck` and `npm run build` on the feature branch before committing.
4. The question bank is not seeded. Import reviewed questions and confirm each track has enough active questions for 15/25/50 question challenges before enabling play.
5. Run two-account integration tests for simultaneous acceptance, both-ready start, timeout boundaries, duplicate answer submissions, cancellation, heartbeat loss, app backgrounding, reconnect, and asynchronous completion.
6. The current leaderboard query aggregates the current year's completed Daily Challenge scores. Weekly/monthly totals and preserved daily/weekly/monthly/yearly personal-best records from the earlier product discussion are not implemented in this patch and need a separate approved scope before release.

## Deployment isolation

The feature workflow performs checks only. The existing deployment workflow is guarded to `main`. Keep this work on `feature/fixit-arena`; do not merge or apply the migration until all release gates are satisfied and the user approves release.
