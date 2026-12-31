# Frontend integration

The replacement `FixItArena.tsx` wires the friend flow to `arena_friend_hold_stake` before `arena_friend_ready`, and uses `arena_friend_submit_answer` for friend matches. Daily Challenge continues to use `arena_submit_answer` and `arena_present_question`.

The profile summary calls the existing `get_my_reward_summary()` RPC and displays `arena_points_earned` separately from the shared points balance.

The database migration must be applied before this frontend is deployed. This patch does not deploy or apply migrations.
