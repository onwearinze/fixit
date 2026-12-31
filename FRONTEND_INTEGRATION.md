# Frontend integration

The supplied `FixItArena.tsx` already contains the integration changes:
- waiting and in-progress Friend Challenges send a heartbeat every five seconds;
- active-match polling calls `arena_friend_status` before reading the shared round;
- reload restores the shared round and saved answer state;
- waiting-room UI exposes the five-minute abandoned-opponent cancellation action;
- personal performance reads `arena_period_scores` and `arena_personal_records` under the existing user-scoped RLS policies.

No changes are made to the existing visual language beyond the compact personal-records panel.
