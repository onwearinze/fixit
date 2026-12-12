create schema if not exists private;

create table if not exists private.user_engagement (
  user_id uuid primary key references auth.users(id) on delete cascade,
  last_activity_at timestamptz not null default now(),
  last_activity_source text not null default 'account_created',
  engagement_emails_enabled boolean not null default true,
  engagement_unsubscribed_at timestamptz,
  locality_reminder_count integer not null default 0 check (locality_reminder_count between 0 and 4),
  last_locality_reminder_at timestamptz,
  last_weekly_engagement_at timestamptz,
  warning_85_sent_at timestamptz,
  warning_87_sent_at timestamptz,
  warning_89_sent_at timestamptz,
  deletion_completed_at timestamptz,
  updated_at timestamptz not null default now()
);

alter table private.user_engagement enable row level security;
revoke all on private.user_engagement from public, anon, authenticated;
grant all on private.user_engagement to service_role;

create table if not exists private.email_delivery_log (
  id bigint generated always as identity primary key,
  user_id uuid,
  email_type text not null check (email_type in (
    'locality_verification_reminder','weekly_participation','inactivity_day_85','inactivity_day_87','inactivity_day_89'
  )),
  provider_message_id text,
  delivered_at timestamptz not null default now(),
  metadata jsonb not null default '{}'::jsonb
);
alter table private.email_delivery_log enable row level security;
revoke all on private.email_delivery_log from public, anon, authenticated;
grant all on private.email_delivery_log to service_role;
create index if not exists email_delivery_log_user_type_time_idx
  on private.email_delivery_log(user_id,email_type,delivered_at desc);

create or replace function private.mark_user_activity(p_user_id uuid, p_source text, p_at timestamptz default now())
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_user_id is null or p_at is null then return; end if;
  insert into private.user_engagement(user_id,last_activity_at,last_activity_source,updated_at)
  values (p_user_id,p_at,left(coalesce(p_source,'database_activity'),100),now())
  on conflict (user_id) do update
    set last_activity_source = case when excluded.last_activity_at >= private.user_engagement.last_activity_at then excluded.last_activity_source else private.user_engagement.last_activity_source end,
        last_activity_at = greatest(private.user_engagement.last_activity_at,excluded.last_activity_at),
        warning_85_sent_at = case when excluded.last_activity_at > private.user_engagement.last_activity_at then null else private.user_engagement.warning_85_sent_at end,
        warning_87_sent_at = case when excluded.last_activity_at > private.user_engagement.last_activity_at then null else private.user_engagement.warning_87_sent_at end,
        warning_89_sent_at = case when excluded.last_activity_at > private.user_engagement.last_activity_at then null else private.user_engagement.warning_89_sent_at end,
        deletion_completed_at = case when excluded.last_activity_at > private.user_engagement.last_activity_at then null else private.user_engagement.deletion_completed_at end,
        updated_at = now();
end; $$;
revoke all on function private.mark_user_activity(uuid,text,timestamptz) from public, anon, authenticated;

create or replace function private.capture_user_activity()
returns trigger language plpgsql security definer set search_path = '' as $$
declare actor uuid;
begin
  actor := auth.uid();
  if actor is null then return coalesce(new,old); end if;
  if tg_table_schema = 'public' and tg_table_name = 'profiles' then
    if (tg_op = 'DELETE' and old.id = actor) or (tg_op <> 'DELETE' and new.id = actor) then
      perform private.mark_user_activity(actor,'profiles:' || lower(tg_op),now());
    end if;
  else
    perform private.mark_user_activity(actor,tg_table_name || ':' || lower(tg_op),now());
  end if;
  return coalesce(new,old);
end; $$;
revoke all on function private.capture_user_activity() from public, anon, authenticated;

create or replace function private.capture_auth_activity()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    perform private.mark_user_activity(new.id,'account_created',coalesce(new.created_at,now()));
  elsif new.last_sign_in_at is not null and (old.last_sign_in_at is null or new.last_sign_in_at > old.last_sign_in_at) then
    perform private.mark_user_activity(new.id,'successful_sign_in',new.last_sign_in_at);
  end if;
  return new;
end; $$;
revoke all on function private.capture_auth_activity() from public, anon, authenticated;

drop trigger if exists fixit_capture_auth_activity_insert on auth.users;
create trigger fixit_capture_auth_activity_insert after insert on auth.users for each row execute function private.capture_auth_activity();
drop trigger if exists fixit_capture_auth_activity_signin on auth.users;
create trigger fixit_capture_auth_activity_signin after update of last_sign_in_at on auth.users for each row execute function private.capture_auth_activity();

do $$ declare t text;
begin
  foreach t in array array['profiles','needs','need_votes','need_challenges','voting_ballots','govrep_claim_votes','locality_verification_requests','govrep_applications','volunteer_applications','need_milestones','need_milestone_updates','referrals','voting_polls','profile_demographics'] loop
    execute format('drop trigger if exists fixit_capture_user_activity on public.%I',t);
    execute format('create trigger fixit_capture_user_activity after insert or update or delete on public.%I for each row execute function private.capture_user_activity()',t);
  end loop;
end $$;

insert into private.user_engagement(user_id,last_activity_at,last_activity_source)
select id, greatest(coalesce(last_sign_in_at,created_at),created_at), case when last_sign_in_at is null then 'account_created' else 'successful_sign_in' end
from auth.users on conflict (user_id) do nothing;
