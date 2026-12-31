# FixIt Arena — Second Corrective Patch

Target branch: `feature/fixit-arena` only. Do not merge to `main` or apply to production as part of this patch.

## Contents

- `supabase/migrations/20261231210000_fixit_arena_friend_pool_and_start.sql`
  - Identifies the challenge owner from `arena_sessions.owner_id`, not `ready_at` ordering.
  - Locks the session before evaluating readiness and starting.
  - Restricts start authority to the challenge creator.
  - Uses `DISTINCT question_id` in the friend pool so multi-year usage rows cannot duplicate a question in one match.
  - Retains the existing category compatibility rules and Daily-Challenge-only pool.
- `scripts/apply-frontend-corrections.py`
  - Makes the existing `FixItArena.tsx` call `arena_sync_daily_miss()` and `arena_resume_active_session()` after membership loads.
  - Restores waiting/in-progress/result-only sessions after reload.
  - Resumes the active question with the server-reported remaining time rather than resetting to 50 seconds.
  - The script asserts each expected source anchor before writing, and aborts rather than silently applying to a different component version.

## Important limits

This patch does not yet synchronise friend players to a shared question index. The current schema stores `current_index` and `question_presented_at` per participant, and the existing answer/timeout flow is per-player. A correct live-together implementation needs a separately designed shared-round model and coordinated server RPCs; this patch does not pretend that per-player recovery solves that requirement.

Weekly/monthly/yearly aggregates and personal-best rows created by the first migration remain database records. The current Arena UI still does not display those records, and this patch does not add a personal-records panel. The current national/state leaderboard continues to use the existing leaderboard RPC.

Missed attempts are synchronised when an eligible user next opens Arena after 9 pm WAT. Exact 9 pm recording when a user never returns still requires a verified scheduled database job; no cron extension or schedule is assumed here.

## Apply locally

1. Confirm `git branch --show-current` returns `feature/fixit-arena`.
2. Extract this patch into the repository root, preserving paths.
3. Run `python scripts/apply-frontend-corrections.py` from the repository root.
4. Review `git diff --` for the component and migration.
5. Run `npm run typecheck`, `npm run build`, and `git diff --check`.
6. Test on a Supabase staging project first. Do not apply either new Arena migration to production yet.

The SQL migration must be applied after `20261231190000_fixit_arena_annual_rotation_resume_and_records.sql`.
