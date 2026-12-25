create table if not exists public.fix_ai_social_sources (
  id uuid primary key default gen_random_uuid(),
  platform text not null check (platform in ('youtube','tiktok','reddit')),
  source_type text not null check (source_type in ('topic_search','channel_search','subreddit_search')),
  source_key text not null unique,
  query text not null,
  display_name text not null,
  enabled boolean not null default true,
  priority smallint not null default 100,
  last_collected_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.fix_ai_social_posts (
  id uuid primary key default gen_random_uuid(),
  platform text not null check (platform in ('youtube','tiktok','reddit')),
  external_id text not null,
  source_id uuid references public.fix_ai_social_sources(id) on delete set null,
  source_name text,
  title text not null default '',
  body text not null default '',
  url text not null,
  author text,
  published_at timestamptz,
  collected_at timestamptz not null default now(),
  engagement jsonb not null default '{}'::jsonb,
  classification text not null default 'unclassified'
    check (classification in ('verified_reporting','official_announcement','interview','opinion','public_allegation','public_discussion','unclassified')),
  metadata jsonb not null default '{}'::jsonb,
  unique(platform, external_id)
);

create table if not exists public.fix_ai_social_collection_logs (
  id bigint generated always as identity primary key,
  source_id uuid references public.fix_ai_social_sources(id) on delete set null,
  platform text not null check (platform in ('youtube','tiktok','reddit')),
  endpoint text not null,
  status text not null check (status in ('success','no_results','provider_error','request_error','skipped')),
  result_count integer not null default 0,
  run_id text,
  provider_http_status integer,
  error_message text,
  created_at timestamptz not null default now()
);

create index if not exists fix_ai_social_posts_published_idx
  on public.fix_ai_social_posts (published_at desc);
create index if not exists fix_ai_social_posts_platform_published_idx
  on public.fix_ai_social_posts (platform, published_at desc);
create index if not exists fix_ai_social_posts_source_idx
  on public.fix_ai_social_posts (source_id, collected_at desc);
create index if not exists fix_ai_social_logs_created_idx
  on public.fix_ai_social_collection_logs (created_at desc);

alter table public.fix_ai_social_sources enable row level security;
alter table public.fix_ai_social_posts enable row level security;
alter table public.fix_ai_social_collection_logs enable row level security;
revoke all on public.fix_ai_social_sources from anon, authenticated;
revoke all on public.fix_ai_social_posts from anon, authenticated;
revoke all on public.fix_ai_social_collection_logs from anon, authenticated;
grant all on public.fix_ai_social_sources to service_role;
grant all on public.fix_ai_social_posts to service_role;
grant all on public.fix_ai_social_collection_logs to service_role;
grant usage, select on sequence public.fix_ai_social_collection_logs_id_seq to service_role;

insert into public.fix_ai_social_sources
  (platform, source_type, source_key, query, display_name, priority)
values
  ('youtube','topic_search','yt-channels-tv-nigeria','"Channels Television" Nigeria news','Channels Television',10),
  ('youtube','topic_search','yt-tvc-news-nigeria','"TVC News" Nigeria news','TVC News',20),
  ('youtube','topic_search','yt-arise-news-nigeria','"ARISE News" Nigeria','ARISE News',30),
  ('youtube','topic_search','yt-nta-nigeria-news','"NTA" Nigeria news','NTA',40),
  ('youtube','topic_search','yt-ait-nigeria-news','"AIT" Nigeria news','AIT',50),
  ('youtube','topic_search','yt-news-central-nigeria','"News Central" Nigeria','News Central',60),
  ('tiktok','topic_search','tt-nigeria-current-affairs','Nigeria current affairs government community news','TikTok Nigeria current affairs',70),
  ('tiktok','topic_search','tt-nigeria-civic-issues','Nigeria civic issues public services infrastructure','TikTok Nigeria civic issues',80),
  ('reddit','topic_search','rd-nigeria-current-affairs','Nigeria current affairs government news','Reddit Nigeria current affairs',90),
  ('reddit','topic_search','rd-nigeria-community-issues','Nigeria community issues public services infrastructure','Reddit Nigeria community issues',100)
on conflict (source_key) do nothing;
