-- Facebook hourly auto-publisher.
-- Applied to production on 2026-12-30. This file records the database
-- objects and scheduler configuration in source control for reproducibility.

create table if not exists public.fixit_fb_auto_publish_state (
  singleton boolean primary key default true check (singleton),
  cycle_no bigint not null default 1,
  updated_at timestamptz not null default now()
);

create table if not exists public.fixit_fb_auto_publish_log (
  id uuid primary key default gen_random_uuid(),
  cycle_no bigint not null,
  content_type text not null check (content_type in ('report', 'poll')),
  source_id uuid not null,
  facebook_post_id text not null,
  permalink text not null,
  posted_at timestamptz not null default now(),
  unique (cycle_no, content_type, source_id)
);

insert into public.fixit_fb_auto_publish_state (singleton, cycle_no)
values (true, 1)
on conflict (singleton) do nothing;

alter table public.fixit_fb_auto_publish_state enable row level security;
alter table public.fixit_fb_auto_publish_log enable row level security;

revoke all on table public.fixit_fb_auto_publish_state from anon, authenticated;
revoke all on table public.fixit_fb_auto_publish_log from anon, authenticated;
grant all on table public.fixit_fb_auto_publish_state to service_role;
grant all on table public.fixit_fb_auto_publish_log to service_role;

-- The Edge Function validates FIXIT_ENGAGEMENT_CRON_SECRET itself.
-- The scheduled request obtains the shared token from Vault at execution time.
select cron.schedule(
  'fixit-facebook-hourly-publisher',
  '0 * * * *',
  $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/fixit-facebook-hourly-publisher',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'fixit_engagement_cron_token')
      ),
      body := jsonb_build_object('trigger', 'hourly_auto_publish')
    );
  $job$
);
