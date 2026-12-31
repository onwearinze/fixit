# FixIt Arena corrected patch — based on live `feature/fixit-arena`

Base branch: `feature/fixit-arena` (not `main`).
Base migration: `20261231140000_create_fixit_arena.sql`.
This patch is additive and creates only `arena_*` tables/functions/policies plus a least-privilege grant correction on `arena_questions`.

## Included
- Annual global question uniqueness, while allowing a History/Current Affairs question allocated on a given WAT day to be shared by tracks on that same day.
- Friend challenge question pool restricted to questions already allocated to a Daily Challenge.
- Daily attempt ledger and idempotent missed-zero synchronisation after 9 pm WAT.
- Durable weekly/monthly/yearly aggregate rows and daily/weekly/monthly/yearly personal-best records.
- Server-side active-session resume RPC; elapsed current question is recorded as timed out.
- Corrected question table grants; no access to answer keys.

## Important implementation boundary
This migration is a database patch, not a complete certified release. The current React component in the live branch does not yet call `arena_resume_active_session()` or `arena_sync_daily_miss()`, nor does it render the resumed result payload. Those client changes must be applied and tested before the reload/missed-attempt requirements are considered complete. The migration deliberately does not claim those UI behaviours are finished.

## Capacity and allocation
The allocator will not recycle a question in the same calendar year. Shared questions can appear in more than one track on the same day. If the eligible unused pool is insufficient, start fails with an explicit error instead of reusing a question.

A target of 6,000 eligible questions per track is appropriate for 15-question daily play across a 365-day year, but the total bank and category counts must support the Art, Science and shared-category requirements. The bank must be expanded and validated before the year is fully covered.

## Apply/test
1. Confirm the local branch is `feature/fixit-arena`.
2. Apply this migration to a Supabase staging project first.
3. Inspect SQL function definitions and run Supabase security/performance advisors.
4. Test concurrent starts on the same day and across tracks, same-day shared-question overlap, no cross-day annual reuse, insufficient-pool behaviour, missed attempts, finish aggregates and friend-pool eligibility.
5. Do not apply to production or merge to `main` until the frontend resume/missed-attempt integration and all tests pass.

## Known follow-up needed before release
- Wire `arena_sync_daily_miss` and `arena_resume_active_session` into `FixItArena.tsx`.
- Correctly handle `result_only` and the waiting-friend resume flow in the UI.
- Confirm friend challenge heartbeat/forfeit behaviour and per-player synchronisation with two real test accounts.
- Add a scheduled 9 pm WAT job if zero-score missed attempts must be recorded even when a user never opens FixIt again. Current RPC records missed attempts when the user next opens Arena after 9 pm.
- Add tests for track allocation category counts and verify shared History/Current Affairs distribution. The database allocator must be reviewed before production; it is intentionally isolated from civic features.
