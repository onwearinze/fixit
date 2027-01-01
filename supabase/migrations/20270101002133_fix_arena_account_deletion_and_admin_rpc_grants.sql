-- Preserve Arena financial/history rows while allowing account deletion.
-- Historical UUIDs remain as audit references; no reward, payout or settlement rows are deleted.
alter table public.arena_reward_settlements
  drop constraint if exists arena_reward_settlements_user_id_fkey;

alter table public.arena_annual_payouts
  drop constraint if exists arena_annual_payouts_user_id_fkey;

alter table public.arena_daily_question_sets
  drop constraint if exists arena_daily_question_sets_created_by_fkey;

-- is_admin() is meaningful only for authenticated sessions.
revoke execute on function public.is_admin() from anon;
grant execute on function public.is_admin() to authenticated;
