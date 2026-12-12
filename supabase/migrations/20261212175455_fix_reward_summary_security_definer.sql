-- The reward summary must execute as its trusted owner so it can call the
-- private qualifying-points helper without exposing that helper to clients.
-- The function only reads the caller's own ledger via auth.uid().
alter function public.get_my_reward_summary() security definer;
alter function public.get_my_reward_summary() set search_path = public;
revoke all on function public.get_my_reward_summary() from public, anon;
grant execute on function public.get_my_reward_summary() to authenticated;
