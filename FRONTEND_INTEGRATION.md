# Frontend integration

No frontend changes are required for this correction.

The existing frontend continues to call:
- `arena_friend_forfeit(p_session_id)` for manual cancellation/forfeiture.
- `arena_friend_status(p_session_id)` for opponent status polling.

Both RPCs now use the same server-side settlement routine. Automatic inactivity detection settles the escrow in the database before returning the opponent-forfeited status.
