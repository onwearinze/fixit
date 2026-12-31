# Patch notes — FixIt Arena final closure

- Target: `feature/fixit-arena`; do not touch `main`.
- New migration: `supabase/migrations/20261231235955_fixit_arena_heartbeat_lifecycle_and_statistics.sql`.
- Updated frontend: `src/components/FixItArena.tsx` and `src/components/fixit-arena.css`.
- Updated feature CI: `.github/workflows/fixit-arena-ci.yml`.
- New validator: `scripts/validate-postgres-migrations.py`.

Timeout policy:
- Other participant may cancel a waiting challenge once the abandoned participant has had no heartbeat/activity for 5 minutes.
- Waiting challenge expires automatically after 30 minutes without activity by either participant; held stakes are refunded.
- Active-match inactivity forfeiture uses a 5-minute heartbeat threshold.
- Heartbeat, status checks, cancellation, and settlement share one advisory-lock key to make the race deterministic.

This patch does not change FixIt registration/locality verification, civic leaderboard calculations, or the shared qualifying-points currency. It does not apply migrations, commit, push, or merge anything.
