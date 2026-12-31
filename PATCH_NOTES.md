# FixIt Arena — final Friend Forfeit settlement correction

This migration is an additive final correction to the existing Arena reward migrations.

## Covers
- Creator cancels a waiting challenge before an opponent joins: any stake actually held is returned.
- Either participant cancels a waiting challenge after one or both stakes have been held: all held stakes are returned.
- A participant manually forfeits an in-progress match: the remaining participant receives the full 10.00 ledger credit (their own stake returned plus the opponent's stake).
- `arena_friend_status()` detects an inactive opponent and calls the same settlement function, rather than only setting `forfeited=true`.
- A missing `last_seen_at` falls back to readiness, match start, or session creation time for inactivity detection.
- Advisory/session row locks and unique ledger idempotency keys prevent duplicate settlement.

## Apply order
Keep the existing migrations in this order:
1. `20261231230000_fixit_arena_rewards_stages_1_to_5.sql`
2. `20261231235900_fixit_arena_six_findings_correction.sql`
3. `20261231235930_fixit_arena_friend_forfeit_stake_settlement.sql`
4. `20261231235945_fixit_arena_final_forfeit_settlement.sql`

This migration replaces `arena_friend_forfeit()` and `arena_friend_status()` and adds a private-by-permission helper `arena_friend_settle_forfeit()`. It does not change frontend calls or the existing RPC signatures.

## Safety
Do not apply to production until the preceding migrations have been reviewed and applied in order in a disposable/staging database. Verify the expected tables and columns exist, then test waiting cancellation with zero, one and two held stakes, manual in-progress forfeiture, automatic inactivity forfeiture, and repeated calls. No production database changes are made by creating this patch.
