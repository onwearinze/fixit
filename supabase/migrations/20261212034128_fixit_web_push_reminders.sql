-- Browser push subscriptions and reminder cadence for locality verification.
alter table private.user_engagement
  add column if not exists locality_push_count integer not null default 0 check (locality_push_count between 0 and 4),
  add column if not exists last_locality_push_at timestamptz;

create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.push_subscriptions enable row level security;
revoke all on public.push_subscriptions from anon, public;
grant select, insert, update, delete on public.push_subscriptions to authenticated;
create policy "Users manage their own push subscriptions" on public.push_subscriptions
  for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
grant all on public.push_subscriptions to service_role;
create index if not exists push_subscriptions_user_id_idx on public.push_subscriptions(user_id);

create or replace function public.engagement_update_user(p_user_id uuid, p_patch jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_patch ? 'locality_reminder_count' then
    update private.user_engagement set locality_reminder_count=(p_patch->>'locality_reminder_count')::integer,last_locality_reminder_at=(p_patch->>'last_locality_reminder_at')::timestamptz where user_id=p_user_id;
  elsif p_patch ? 'locality_push_count' then
    update private.user_engagement set locality_push_count=(p_patch->>'locality_push_count')::integer,last_locality_push_at=(p_patch->>'last_locality_push_at')::timestamptz where user_id=p_user_id;
  elsif p_patch ? 'last_weekly_engagement_at' then
    update private.user_engagement set last_weekly_engagement_at=(p_patch->>'last_weekly_engagement_at')::timestamptz where user_id=p_user_id;
  elsif p_patch ? 'engagement_emails_enabled' then
    update private.user_engagement set engagement_emails_enabled=(p_patch->>'engagement_emails_enabled')::boolean,engagement_unsubscribed_at=(p_patch->>'engagement_unsubscribed_at')::timestamptz where user_id=p_user_id;
  elsif p_patch ? 'warning_85_sent_at' then
    update private.user_engagement set warning_85_sent_at=(p_patch->>'warning_85_sent_at')::timestamptz where user_id=p_user_id;
  elsif p_patch ? 'warning_87_sent_at' then
    update private.user_engagement set warning_87_sent_at=(p_patch->>'warning_87_sent_at')::timestamptz where user_id=p_user_id;
  elsif p_patch ? 'warning_89_sent_at' then
    update private.user_engagement set warning_89_sent_at=(p_patch->>'warning_89_sent_at')::timestamptz where user_id=p_user_id;
  else raise exception 'Unsupported engagement update'; end if;
end; $$;
revoke all on function public.engagement_update_user(uuid,jsonb) from public, anon, authenticated;
grant execute on function public.engagement_update_user(uuid,jsonb) to service_role;
