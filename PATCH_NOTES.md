# FixIt Arena rewards — replacement patch

Target branch: `feature/fixit-arena`
Migration: `20261231230000_fixit_arena_rewards_stages_1_to_5.sql`

This replacement is based on the supplied branch archive, not on an assumed frontend or schema.

## Included corrections
- Keeps the existing `fixit_user_qualifying_points(uuid)` bigint function contract intact. Adds a separate decimal helper for the qualifying badge total.
- Uses `numeric(14,2)` for the shared points ledger and qualifying badge award snapshot.
- Adds an idempotency-key unique index for Arena ledger transactions.
- Removes the duplicate stake-function definition.
- Serialises stake requests per user and requires both 5.00-point stakes to be held before a friend match can start.
- Uses the server-owned `arena_sessions.shared_round_index` for friend rounds; the round advances only after both answers are recorded.
- Calls friend settlement after both participants submit the final answer.
- Connects the frontend to stake locking and the friend-answer RPC; daily challenge calls remain on the daily RPC.
- Displays Arena-earned points separately in the existing profile reward summary, using a field-specific formatter.

## Important validation boundary
This is a source patch for the feature branch. It has not been applied to Supabase production and has not been committed or pushed to GitHub.

The annual pool settlement path in the original Stage 1–5 SQL still requires a full database-level test before production use. In particular, verify payout crediting, exact-cent reconciliation, state-scoped ranking, and the scheduled New Year execution against the live schema. Do not treat this migration as production-ready until those tests pass.

## Apply
Extract the files into the root of `feature/fixit-arena`, replacing the matching files. Review `git diff` and run the project CI/build before committing.
