-- Atomic per-user request limit for Fix AI: 20 requests per rolling minute.
create table if not exists public.fix_ai_rate_limits (
  user_id uuid primary key references auth.users(id) on delete cascade,
  window_started_at timestamptz not null default now(),
  request_count integer not null default 0
);

alter table public.fix_ai_rate_limits enable row level security;

revoke all on public.fix_ai_rate_limits from public, anon, authenticated;

create or replace function public.fix_ai_allow_request()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_started_at timestamptz;
  v_count integer;
  v_now timestamptz := pg_catalog.clock_timestamp();
begin
  if v_user_id is null then
    return false;
  end if;

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(v_user_id::text));

  select window_started_at, request_count
    into v_started_at, v_count
    from public.fix_ai_rate_limits
    where user_id = v_user_id
    for update;

  if not found then
    insert into public.fix_ai_rate_limits(user_id, window_started_at, request_count)
    values (v_user_id, v_now, 1);
    return true;
  end if;

  if v_started_at <= v_now - interval '1 minute' then
    update public.fix_ai_rate_limits
      set window_started_at = v_now, request_count = 1
      where user_id = v_user_id;
    return true;
  end if;

  if v_count >= 20 then
    return false;
  end if;

  update public.fix_ai_rate_limits
    set request_count = request_count + 1
    where user_id = v_user_id;

  return true;
end;
$$;

-- The RPC is intentionally callable by signed-in users, but only performs
-- a caller-scoped counter check and returns a boolean. It never returns rows.
-- Keep its privileged owner explicit and remove inherited/default execution.
alter function public.fix_ai_allow_request() owner to postgres;

revoke all on function public.fix_ai_allow_request()
  from public, anon, authenticated, service_role;

grant execute on function public.fix_ai_allow_request() to authenticated;

comment on function public.fix_ai_allow_request() is
  'Atomically allows at most 20 Fix AI requests per authenticated user per minute.';
