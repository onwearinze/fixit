create extension if not exists pg_cron with schema pg_catalog;

create table if not exists public.site_seasonal_themes (
 theme_key text primary key,
 starts_at timestamptz not null,
 ends_at timestamptz not null,
 config jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now(),
 constraint valid_seasonal_window check(ends_at>starts_at)
);

alter table public.site_seasonal_themes enable row level security;

revoke all on public.site_seasonal_themes from anon,authenticated;
grant select on public.site_seasonal_themes to anon,authenticated;

drop policy if exists "Seasonal themes public read"
 on public.site_seasonal_themes;

create policy "Seasonal themes public read"
 on public.site_seasonal_themes
 for select to anon,authenticated
 using(true);

insert into public.site_seasonal_themes
 (theme_key,starts_at,ends_at,config)
values
 (
  'christmas-2026',
  now(),
  '2027-01-01 00:00:00+01',
  '{"palette":"christmas"}'::jsonb
 ),
 (
  'new-year-2027',
  '2027-01-01 00:00:00+01',
  '2027-01-20 00:00:00+01',
  '{"palette":"new-year"}'::jsonb
 )
on conflict(theme_key) do update set
 starts_at=excluded.starts_at,
 ends_at=excluded.ends_at,
 config=excluded.config;

create table if not exists public.seasonal_flower_splash_claims(
 user_id uuid not null references auth.users(id) on delete cascade,
 local_date date not null,
 created_at timestamptz not null default now(),
 primary key(user_id,local_date)
);

alter table public.seasonal_flower_splash_claims enable row level security;
revoke all on public.seasonal_flower_splash_claims from anon,authenticated;

create or replace function public.claim_daily_flower_splash()
returns boolean
language plpgsql
security definer
set search_path=''
as $$
declare
 v_user uuid:=auth.uid();
 v_count integer;
begin
 if v_user is null then return false; end if;

 insert into public.seasonal_flower_splash_claims(user_id,local_date)
 values(v_user,(now() at time zone 'Africa/Lagos')::date)
 on conflict(user_id,local_date) do nothing;

 get diagnostics v_count=row_count;
 return v_count=1;
end;
$$;

revoke all on function public.claim_daily_flower_splash() from public,anon;
grant execute on function public.claim_daily_flower_splash() to authenticated;

create or replace function public.cleanup_fixit_seasonal_themes_2027()
returns void
language plpgsql
security definer
set search_path=''
as $$
begin
 delete from public.site_seasonal_themes
 where theme_key in ('christmas-2026','new-year-2027');

 perform cron.unschedule('fixit-seasonal-theme-cleanup-2027');
end;
$$;

select cron.unschedule(jobid)
from cron.job
where jobname='fixit-seasonal-theme-cleanup-2027';

select cron.schedule(
 'fixit-seasonal-theme-cleanup-2027',
 '0 23 19 1 *',
 'select public.cleanup_fixit_seasonal_themes_2027();'
);
