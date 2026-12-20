-- Fix AI private chat storage. Every row is owned by one authenticated FixIt user.
create table if not exists public.fix_ai_user_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  history_enabled boolean not null default false,
  memory_enabled boolean not null default false,
  personal_memory text not null default '' check (char_length(personal_memory) <= 2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.fix_ai_conversations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null default 'New conversation' check (char_length(title) <= 120),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists fix_ai_conversations_owner_updated_idx
  on public.fix_ai_conversations(user_id, updated_at desc);

create table if not exists public.fix_ai_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.fix_ai_conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('user','assistant')),
  content text not null check (char_length(content) between 1 and 8000),
  created_at timestamptz not null default now()
);
create index if not exists fix_ai_messages_conversation_created_idx
  on public.fix_ai_messages(conversation_id, created_at);

alter table public.fix_ai_user_settings enable row level security;
alter table public.fix_ai_conversations enable row level security;
alter table public.fix_ai_messages enable row level security;

revoke all on public.fix_ai_user_settings from anon;
revoke all on public.fix_ai_conversations from anon;
revoke all on public.fix_ai_messages from anon;
grant select, insert, update, delete on public.fix_ai_user_settings to authenticated;
grant select, insert, update, delete on public.fix_ai_conversations to authenticated;
grant select, insert, update, delete on public.fix_ai_messages to authenticated;

drop policy if exists "Fix AI settings owner only" on public.fix_ai_user_settings;
create policy "Fix AI settings owner only" on public.fix_ai_user_settings
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "Fix AI conversations owner only" on public.fix_ai_conversations;
create policy "Fix AI conversations owner only" on public.fix_ai_conversations
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "Fix AI messages owner only" on public.fix_ai_messages;
create policy "Fix AI messages owner only" on public.fix_ai_messages
  for all to authenticated
  using (
    (select auth.uid()) = user_id
    and exists (
      select 1 from public.fix_ai_conversations c
      where c.id = conversation_id and c.user_id = (select auth.uid())
    )
  )
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1 from public.fix_ai_conversations c
      where c.id = conversation_id and c.user_id = (select auth.uid())
    )
  );

comment on table public.fix_ai_user_settings is 'Private Fix AI settings and user-controlled memory. Never shared for model training.';
comment on table public.fix_ai_conversations is 'Private Fix AI conversation metadata, owned by one authenticated user.';
comment on table public.fix_ai_messages is 'Private Fix AI messages, protected by owner-only RLS.';
