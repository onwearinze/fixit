-- Arena console personal performance metrics.
-- Uses the existing daily personal record and weekly period totals, and derives
-- current/longest participation streaks from completed daily challenge days.
begin;

create or replace function public.arena_get_console_personal_performance()
returns table(
  best_score integer,
  weekly_best_score integer,
  current_streak integer,
  longest_streak integer
)
language sql
security definer
set search_path = ''
as $$
  with daily_days as (
    select distinct day_key
      from public.arena_daily_attempts
     where user_id = auth.uid()
       and status = 'completed'
  ),
  islands as (
    select day_key,
           day_key - (row_number() over (order by day_key))::integer as island_key
      from daily_days
  ),
  streaks as (
    select island_key, min(day_key) as first_day, max(day_key) as last_day,
           count(*)::integer as day_count
      from islands
     group by island_key
  ),
  daily_record as (
    select coalesce(max(best_score), 0)::integer as value
      from public.arena_personal_records
     where user_id = auth.uid() and record_type = 'daily'
  ),
  weekly_record as (
    select coalesce(max(total_score), 0)::integer as value
      from public.arena_period_scores
     where user_id = auth.uid() and period_type = 'week'
  )
  select daily_record.value,
         weekly_record.value,
         coalesce((select day_count from streaks
                    where last_day = (select max(day_key) from daily_days)
                      and last_day >= (now() at time zone 'Africa/Lagos')::date - 1), 0),
         coalesce((select max(day_count) from streaks), 0)
    from daily_record cross join weekly_record;
$$;

revoke all on function public.arena_get_console_personal_performance() from public, anon;
grant execute on function public.arena_get_console_personal_performance() to authenticated;

commit;
