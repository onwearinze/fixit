# FixIt Arena — final closure patch (findings 1–10)

Target branch: `feature/fixit-arena` only. This patch is additive and must be applied after the existing Arena reward, shared-round, and final forfeiture migrations, including `20261231235945_fixit_arena_final_forfeit_settlement.sql`.

## Included

1. **Heartbeat race closure:** heartbeat, stale-status detection, abandoned cancellation, and forfeiture settlement serialize on the same transaction advisory lock and session row. A late heartbeat cannot revive a session after forfeiture wins the lock.
2. **Active-match status polling:** the client polls `arena_friend_status` as well as the shared round state; automatic inactivity forfeiture is now actually invoked during play.
3. **Reload recovery:** an in-progress Friend Challenge reloads from the server's shared round state even if the participant-local resume record reports the participant has finished their own questions.
4. **Waiting-state answer recovery:** `arena_friend_round_state` now reports whether the current participant already answered, the saved answer, and whether it timed out. The UI restores the locked/waiting state instead of allowing a duplicate submission.
5. **Safe Arena exit:** `arena_leave()` settles any active/waiting Friend Challenge before deactivating membership. Daily attempts retain their existing rules.
6. **Abandoned challenge expiry/refund:** waiting challenges expire 30 minutes after the last participant activity. The other participant may cancel after the abandoned participant has been inactive for five minutes. Held stakes are refunded through the existing idempotent forfeiture settlement. A one-minute `pg_cron` job is installed when `pg_cron` is available; waiting-room polling is the fallback.
7. **Annual payout badge progression:** an inserted `arena_annual_payout` ledger credit immediately triggers the existing permanent badge-award function.
8. **Idempotent start:** repeat start requests return the already-started session rather than failing because its status has changed.
9. **Personal statistics:** the Arena interface displays the user's persisted daily/weekly/monthly/yearly personal records and recent period aggregates.
10. **PostgreSQL migration CI:** the Arena workflow parses every migration with PostgreSQL's `pglast` parser in addition to TypeScript checking and the production build.

## Apply on the feature branch

From the FixIt repository root, with `feature/fixit-arena` checked out:

```bash
unzip -o FixIt-Arena-Final-Closure-Patch.zip -d /tmp/fixit-arena-final-closure
cp -r /tmp/fixit-arena-final-closure/fixit-arena-final-closure/* .
git diff --check
```

Then run:

```bash
npm run typecheck
npm run build
python scripts/validate-postgres-migrations.py
```

Commit and push only after reviewing `git status --short` and the diff. Do not merge to `main` or apply the migration to production as part of this patch-copy step.

## Validation boundary

The TSX was syntax-transpiled successfully during patch preparation. The SQL migration was reviewed against the current branch's Arena schema and migration function names, but it has **not** been applied to production or executed against a disposable PostgreSQL/Supabase database here. The new CI parser validates PostgreSQL statement syntax; it does not compile PL/pgSQL bodies or prove runtime semantics. A passing disposable-database migration run and two-client race test remain required before merge.
