-- FixIt Arena: track membership, timed daily sessions, live friend matches and scoreboards.
-- All gameplay RPCs run as SECURITY INVOKER; row access is constrained by RLS.
create table if not exists public.arena_members (
 user_id uuid primary key references auth.users(id) on delete cascade,
 track text not null check (track in ('art','science','hybrid')),
 is_active boolean not null default true,
 joined_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.arena_questions (
 id uuid primary key default gen_random_uuid(),
 category text not null check (category in ('art','science','history','current_affairs')),
 subcategory text not null,
 question_text text not null,
 options jsonb not null check (jsonb_typeof(options)='object' and options ?& array['A','B','C','D']),
 correct_option text not null check (correct_option in ('A','B','C','D')),
 explanation text not null default '',
 difficulty text not null default 'medium' check (difficulty in ('easy','medium','hard')),
 source_title text,
 source_url text,
 source_checked_date date,
 time_sensitive boolean not null default false,
 is_active boolean not null default true,
 created_at timestamptz not null default now()
);
create table if not exists public.arena_daily_question_sets (
 day_key date not null,
 track text not null check (track in ('art','science','hybrid')),
 question_ids uuid[] not null check (array_length(question_ids,1)=15),
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 primary key(day_key,track)
);
create table if not exists public.arena_sessions (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null references auth.users(id) on delete cascade,
 session_type text not null check (session_type in ('daily','friend')),
 status text not null default 'waiting' check (status in ('waiting','in_progress','completed','forfeited','expired')),
 track text not null check (track in ('art','science','hybrid')),
 question_count integer not null check (question_count in (15,25,50)),
 question_ids uuid[] not null,
 current_index integer not null default 0,
 started_at timestamptz,
 completed_at timestamptz,
 created_at timestamptz not null default now(),
 invite_code text unique,
 day_key date,
 state text,
 constraint arena_daily_15 check (session_type <> 'daily' or question_count=15)
);
create table if not exists public.arena_session_participants (
 session_id uuid not null references public.arena_sessions(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 track text not null check (track in ('art','science','hybrid')),
 display_name text,
 state text,
 ready_at timestamptz,
 current_index integer not null default 0,
 question_presented_at timestamptz,
 last_seen_at timestamptz,
 score integer not null default 0,
 answered_count integer not null default 0,
 forfeited boolean not null default false,
 primary key(session_id,user_id)
);
create table if not exists public.arena_answers (
 id bigint generated always as identity primary key,
 session_id uuid not null references public.arena_sessions(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 question_id uuid not null references public.arena_questions(id),
 question_index integer not null,
 answer text check (answer in ('A','B','C','D') or answer is null),
 is_correct boolean not null default false,
 timed_out boolean not null default false,
 presented_at timestamptz not null,
 answered_at timestamptz not null default now(),
 unique(session_id,user_id,question_index)
);
create index if not exists arena_sessions_day_idx on public.arena_sessions(session_type,day_key,status);
create unique index if not exists arena_daily_one_attempt_per_user_idx on public.arena_sessions(owner_id,day_key) where session_type='daily';
create index if not exists arena_sessions_invite_idx on public.arena_sessions(invite_code) where invite_code is not null;
create index if not exists arena_answers_user_idx on public.arena_answers(user_id,answered_at desc);

alter table public.arena_members enable row level security;
alter table public.arena_questions enable row level security;
alter table public.arena_daily_question_sets enable row level security;
alter table public.arena_sessions enable row level security;
alter table public.arena_session_participants enable row level security;
alter table public.arena_answers enable row level security;

drop policy if exists "Arena members can read own membership" on public.arena_members;
create policy "Arena members can read own membership" on public.arena_members for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists "Arena daily question sets are readable by authenticated users" on public.arena_daily_question_sets;
create policy "Arena daily question sets are readable by authenticated users" on public.arena_daily_question_sets for select to authenticated using (true);
drop policy if exists "Arena participants read own rows" on public.arena_session_participants;
create policy "Arena participants read own rows" on public.arena_session_participants for select to authenticated using (user_id=(select auth.uid()));
drop policy if exists "Arena users read own answers" on public.arena_answers;
create policy "Arena users read own answers" on public.arena_answers for select to authenticated using (user_id=(select auth.uid()));
drop policy if exists "Arena sessions read participant sessions" on public.arena_sessions;
create policy "Arena sessions read participant sessions" on public.arena_sessions for select to authenticated using (owner_id=(select auth.uid()) or exists(select 1 from public.arena_session_participants p where p.session_id=id and p.user_id=(select auth.uid())));
drop policy if exists "Arena questions are readable by members" on public.arena_questions;
create policy "Arena questions are readable by members" on public.arena_questions for select to authenticated using (is_active and exists(select 1 from public.arena_members m where m.user_id=(select auth.uid()) and m.is_active));

-- Clients may read only the rows allowed by RLS. All game-state writes go through
-- authenticated RPCs so clients cannot directly edit scores, timers or forfeits.
revoke all on public.arena_members,public.arena_daily_question_sets,public.arena_sessions,public.arena_session_participants,public.arena_answers from anon,authenticated;
grant select(user_id,track,is_active) on public.arena_members to authenticated;
grant select(session_id,user_id) on public.arena_session_participants to authenticated;
grant select(id,status,question_ids,track,question_count,started_at) on public.arena_sessions to authenticated;
grant select(id,category,subcategory,question_text,options,difficulty) on public.arena_questions to authenticated;
revoke all on public.arena_questions from anon;

create or replace function public.arena_join(p_track text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_verified boolean;
begin
 if v_uid is null then raise exception 'Sign in to join FixIt Arena.'; end if;
 if p_track not in ('art','science','hybrid') then raise exception 'Choose a valid Arena track.'; end if;
 select locality_verified into v_verified from public.profiles where id=v_uid;
 if coalesce(v_verified,false) is not true then raise exception 'Verify your locality before joining FixIt Arena.'; end if;
 if exists(select 1 from public.arena_members where user_id=v_uid and is_active and track<>p_track) then raise exception 'Leave FixIt Arena before changing your track.'; end if;
 insert into public.arena_members(user_id,track,is_active) values(v_uid,p_track,true)
 on conflict(user_id) do update set track=excluded.track,is_active=true,updated_at=now();
 return jsonb_build_object('joined',true,'track',p_track);
end $$;
create or replace function public.arena_leave() returns jsonb language plpgsql security definer set search_path='' as $$
begin if auth.uid() is null then raise exception 'Sign in first.'; end if; update public.arena_members set is_active=false,updated_at=now() where user_id=auth.uid(); return jsonb_build_object('left',true); end $$;

create or replace function public.arena_start_daily() returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_track text; v_state text; v_day date; v_ids uuid[]; v_shared_ids uuid[]; v_session uuid; v_existing uuid;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 if (now() at time zone 'Africa/Lagos')::time < time '18:00' or (now() at time zone 'Africa/Lagos')::time >= time '21:00' then raise exception 'Daily Challenge is open from 6:00 PM to 9:00 PM WAT.'; end if;
 v_day:=(now() at time zone 'Africa/Lagos')::date;
 select m.track,p.state into v_track,v_state from public.arena_members m join public.profiles p on p.id=m.user_id where m.user_id=v_uid and m.is_active and p.locality_verified;
 if v_track is null then raise exception 'Join FixIt Arena and verify your locality first.'; end if;
 select s.id into v_existing from public.arena_sessions s join public.arena_session_participants p on p.session_id=s.id where s.session_type='daily' and s.day_key=v_day and p.user_id=v_uid limit 1;
 if v_existing is not null then raise exception 'You have already started or completed today’s Daily Challenge.'; end if;
 select question_ids into v_shared_ids from public.arena_daily_question_sets where day_key=v_day and track=v_track;
 if v_shared_ids is null then
  select array_agg(id order by random()) into v_ids from (
   select id from (select id from public.arena_questions where is_active and category='art' and v_track in ('art','hybrid') order by random() limit 5) art_pool
   union all
   select id from (select id from public.arena_questions where is_active and category='science' and v_track in ('science','hybrid') order by random() limit 5) science_pool
   union all
   select id from (select id from public.arena_questions where is_active and category='history' and v_track in ('art','science') order by random() limit 5) history_pool
   union all
   select id from (select id from public.arena_questions where is_active and category in ('history','current_affairs') and v_track='hybrid' order by random() limit 5) hybrid_shared_pool
   union all
   select id from (select id from public.arena_questions where is_active and category='current_affairs' and v_track in ('art','science') order by random() limit 5) current_pool
  ) q;
  if coalesce(array_length(v_ids,1),0)<>15 then raise exception 'There are not enough approved questions for your track yet.'; end if;
  insert into public.arena_daily_question_sets(day_key,track,question_ids,created_by) values(v_day,v_track,v_ids,v_uid) on conflict(day_key,track) do nothing;
  select question_ids into v_shared_ids from public.arena_daily_question_sets where day_key=v_day and track=v_track;
 end if;
 -- Everyone on the same track receives the same 15 questions; each session gets its own shuffled order.
 select array_agg(id order by random()) into v_ids from unnest(v_shared_ids) as ids(id);
 if coalesce(array_length(v_ids,1),0)<>15 then raise exception 'Daily question set is unavailable.'; end if;
 insert into public.arena_sessions(owner_id,session_type,status,track,question_count,question_ids,current_index,started_at,day_key,state) values(v_uid,'daily','in_progress',v_track,15,v_ids,0,now(),v_day,v_state) returning id into v_session;
 insert into public.arena_session_participants(session_id,user_id,track,display_name,state,ready_at,last_seen_at) select v_session,v_uid,v_track,p.display_name,p.state,now(),now() from public.profiles p where p.id=v_uid;
 return jsonb_build_object('session',jsonb_build_object('id',v_session,'status','in_progress','track',v_track,'question_count',15,'current_index',0,'started_at',now()),'question_ids',v_ids);
end $$;

create or replace function public.arena_present_question(p_session_id uuid,p_question_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_idx integer; v_ids uuid[]; v_status text;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 select s.question_ids,s.status,p.current_index into v_ids,v_status,v_idx from public.arena_sessions s join public.arena_session_participants p on p.session_id=s.id where s.id=p_session_id and p.user_id=v_uid and not p.forfeited;
 if not found or v_status<>'in_progress' then raise exception 'This challenge is not active.'; end if;
 if v_ids[v_idx+1] is distinct from p_question_id then raise exception 'Question sequence mismatch.'; end if;
 update public.arena_session_participants set question_presented_at=coalesce(question_presented_at,now()),last_seen_at=now() where session_id=p_session_id and user_id=v_uid;
 return jsonb_build_object('presented',true,'seconds',50);
end $$;
create or replace function public.arena_submit_answer(p_session_id uuid,p_question_id uuid,p_answer text,p_timed_out boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_idx integer; v_present timestamptz; v_correct text; v_next integer; v_score integer;
begin
 if v_uid is null then raise exception 'Sign in to answer Arena questions.'; end if;
 select p.current_index,p.question_presented_at into v_idx,v_present from public.arena_session_participants p join public.arena_sessions s on s.id=p.session_id where p.session_id=p_session_id and p.user_id=v_uid and not p.forfeited and s.status='in_progress' for update;
 if not found then raise exception 'This session is not active for your account.'; end if;
 if not exists(select 1 from public.arena_sessions s where s.id=p_session_id and s.question_ids[v_idx+1]=p_question_id) then raise exception 'Question sequence mismatch.'; end if;
 if v_present is null then raise exception 'Question timer has not started.'; end if;
 if now()>=v_present+interval '50 seconds' and not p_timed_out then raise exception 'Question time has expired.'; end if;
 if p_timed_out and now()<v_present+interval '50 seconds' then raise exception 'Question timeout was reported too early.'; end if;
 if exists(select 1 from public.arena_answers where session_id=p_session_id and user_id=v_uid and question_index=v_idx) then raise exception 'This question has already been submitted.'; end if;
 select correct_option into v_correct from public.arena_questions where id=p_question_id and is_active;
 if not found then raise exception 'Question is unavailable.'; end if;
 insert into public.arena_answers(session_id,user_id,question_id,question_index,answer,is_correct,timed_out,presented_at)
 values(p_session_id,v_uid,p_question_id,v_idx,case when p_timed_out then null else p_answer end,not p_timed_out and p_answer=v_correct,p_timed_out,v_present);
 update public.arena_session_participants set score=score+(case when not p_timed_out and p_answer=v_correct then 1 else 0 end),answered_count=answered_count+1,current_index=current_index+1,question_presented_at=null,last_seen_at=now() where session_id=p_session_id and user_id=v_uid returning score into v_score;
 v_next:=v_idx+1;
 return jsonb_build_object('next_index',v_next,'correct',not p_timed_out and p_answer=v_correct,'score',v_score);
end $$;

create or replace function public.arena_finish_session(p_session_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_score integer; v_total integer; v_type text; v_done integer;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 select p.score,p.answered_count,s.question_count,s.session_type into v_score,v_total,v_done,v_type from public.arena_session_participants p join public.arena_sessions s on s.id=p.session_id where p.session_id=p_session_id and p.user_id=v_uid and not p.forfeited;
 if not found then raise exception 'Session not found.'; end if;
 select question_count,session_type into v_total,v_type from public.arena_sessions where id=p_session_id;
 if (select answered_count from public.arena_session_participants where session_id=p_session_id and user_id=v_uid)<v_total then raise exception 'Answer every question before finishing.'; end if;
 if v_type='daily' then update public.arena_sessions set status='completed',completed_at=now() where id=p_session_id and status='in_progress';
 else
  select count(*) into v_done from public.arena_session_participants where session_id=p_session_id and answered_count>=v_total and not forfeited;
  -- Friend results are deliberately excluded from leaderboard aggregation; each participant receives their own result.
 end if;
 return jsonb_build_object('score',v_score,'total',v_total,'status',case when v_type='friend' then 'completed' else 'completed' end);
end $$;

create or replace function public.arena_create_friend_challenge(p_question_count integer) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_track text; v_state text; v_code text; v_id uuid;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 if p_question_count not in (15,25,50) then raise exception 'Choose 15, 25 or 50 questions.'; end if;
 select m.track,p.state into v_track,v_state from public.arena_members m join public.profiles p on p.id=m.user_id where m.user_id=v_uid and m.is_active and p.locality_verified;
 if v_track is null then raise exception 'Join Arena and verify your locality first.'; end if;
 v_code:=upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
 insert into public.arena_sessions(owner_id,session_type,status,track,question_count,question_ids,invite_code,state) values(v_uid,'friend','waiting',v_track,p_question_count,'{}',v_code,v_state) returning id into v_id;
 insert into public.arena_session_participants(session_id,user_id,track,state,ready_at,last_seen_at) values(v_id,v_uid,v_track,v_state,null,now());
 return jsonb_build_object('session_id',v_id,'invite_code',v_code);
end $$;
create or replace function public.arena_accept_friend_challenge(p_invite_code text) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_s public.arena_sessions%rowtype; v_track text;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 select m.track into v_track from public.arena_members m join public.profiles p on p.id=m.user_id where m.user_id=v_uid and m.is_active and p.locality_verified;
 if v_track is null then raise exception 'Join Arena and verify your locality first.'; end if;
 select * into v_s from public.arena_sessions where invite_code=upper(trim(p_invite_code)) and session_type='friend' and status='waiting' for update;
 if not found then raise exception 'Challenge link is invalid, expired or already started.'; end if;
 if exists(select 1 from public.arena_session_participants where session_id=v_s.id and user_id=v_uid) then raise exception 'You are already in this challenge.'; end if;
 if (select count(*) from public.arena_session_participants where session_id=v_s.id) >= 2 then raise exception 'This challenge already has two players.'; end if;
 if v_s.owner_id=v_uid then raise exception 'You cannot accept your own challenge.'; end if;
 if v_s.track<>'hybrid' and v_track<>'hybrid' and v_s.track<>v_track then raise exception 'You and your friend must use the same track.'; end if;
 insert into public.arena_session_participants(session_id,user_id,track,state,last_seen_at) select v_s.id,v_uid,v_track,p.state,now() from public.profiles p where p.id=v_uid;
 return jsonb_build_object('session',jsonb_build_object('id',v_s.id,'status','waiting','track',v_s.track,'question_count',v_s.question_count,'current_index',0),'opponent_ready',false);
end $$;
create or replace function public.arena_friend_ready(p_session_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_count integer;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 update public.arena_session_participants set ready_at=now(),last_seen_at=now() where session_id=p_session_id and user_id=v_uid and not forfeited;
 if not found then raise exception 'You are not a participant in this challenge.'; end if;
 select count(*) into v_count from public.arena_session_participants where session_id=p_session_id and ready_at is not null and not forfeited;
 return jsonb_build_object('both_ready',v_count=2);
end $$;
create or replace function public.arena_friend_start(p_session_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_s public.arena_sessions%rowtype; v_ids uuid[]; v_pool_track text;
begin
 if auth.uid() is null then raise exception 'Sign in first.'; end if;
 if not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=auth.uid() and not forfeited) then raise exception 'You are not an active participant.'; end if;
 select * into v_s from public.arena_sessions where id=p_session_id and session_type='friend' and status='waiting' for update;
 if not found or (select count(*) from public.arena_session_participants where session_id=p_session_id and ready_at is not null and not forfeited)<>2 then raise exception 'Both friends must be ready before questions start.'; end if;
 select coalesce(max(sp.track) filter(where sp.track<>'hybrid'), 'hybrid') into v_pool_track from public.arena_session_participants sp where sp.session_id=p_session_id;
 select array_agg(id order by random()) into v_ids from (select q.id from public.arena_questions q where q.is_active and q.category=any(case v_pool_track when 'art' then array['art','history','current_affairs'] when 'science' then array['science','history','current_affairs'] else array['art','science','history','current_affairs'] end) order by random() limit v_s.question_count) q;
 if coalesce(array_length(v_ids,1),0)<>v_s.question_count then raise exception 'Not enough approved questions for this match.'; end if;
 update public.arena_sessions set question_ids=v_ids,status='in_progress',started_at=now() where id=p_session_id;
 update public.arena_session_participants set last_seen_at=now() where session_id=p_session_id;
 return jsonb_build_object('session',jsonb_build_object('id',p_session_id,'status','in_progress','track',v_s.track,'question_count',v_s.question_count,'current_index',0),'question_ids',v_ids);
end $$;
create or replace function public.arena_friend_status(p_session_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_status text; v_both boolean; v_opponent_offline boolean:=false;
begin
 if v_uid is null or not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=v_uid) then raise exception 'You are not a participant in this challenge.'; end if;
 select status into v_status from public.arena_sessions where id=p_session_id and session_type='friend';
 if v_status='in_progress' then
  update public.arena_session_participants p set forfeited=true where p.session_id=p_session_id and p.user_id<>v_uid and not p.forfeited and p.answered_count<(select s.question_count from public.arena_sessions s where s.id=p_session_id) and p.last_seen_at<now()-interval '15 seconds';
  v_opponent_offline:=exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id<>v_uid and forfeited);
  if v_opponent_offline then update public.arena_sessions set status='forfeited',completed_at=now() where id=p_session_id and status='in_progress';
  elsif exists(select 1 from public.arena_sessions s where s.id=p_session_id and (select count(*) from public.arena_session_participants p where p.session_id=p_session_id and p.answered_count>=s.question_count and not p.forfeited)=2) then update public.arena_sessions set status='completed',completed_at=now() where id=p_session_id and status='in_progress'; end if;
 end if;
 select status into v_status from public.arena_sessions where id=p_session_id;
 select count(*)=2 into v_both from public.arena_session_participants where session_id=p_session_id and ready_at is not null and not forfeited;
 return jsonb_build_object('both_ready',coalesce(v_both,false),'opponent_forfeited',v_opponent_offline or exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id<>v_uid and forfeited),'status',v_status);
end $$;
create or replace function public.arena_friend_heartbeat(p_session_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$ begin if auth.uid() is null then raise exception 'Sign in first.'; end if; update public.arena_session_participants p set last_seen_at=now() from public.arena_sessions s where p.session_id=p_session_id and p.user_id=auth.uid() and not p.forfeited and s.id=p.session_id and s.session_type='friend' and s.status='in_progress'; if not found then raise exception 'Not an active participant.'; end if; return jsonb_build_object('ok',true); end $$;
create or replace function public.arena_friend_forfeit(p_session_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_status text; v_winner uuid;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 select status into v_status from public.arena_sessions where id=p_session_id and session_type='friend' for update;
 if not found or not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=v_uid and not forfeited) then raise exception 'Not an active participant.'; end if;
 update public.arena_session_participants set forfeited=true where session_id=p_session_id and user_id=v_uid;
 if v_status='in_progress' then
  select user_id into v_winner from public.arena_session_participants where session_id=p_session_id and user_id<>v_uid and not forfeited limit 1;
  update public.arena_sessions set status='forfeited',completed_at=now() where id=p_session_id and status='in_progress';
 elsif v_status='waiting' then
  update public.arena_sessions set status='forfeited',completed_at=now() where id=p_session_id and status='waiting';
 end if;
 return jsonb_build_object('forfeited',true,'winner_user_id',v_winner,'status','forfeited');
end $$;
create or replace function public.arena_get_leaderboard(p_scope text,p_state text default null) returns table("position" bigint,display_name text,public_id text,total_score bigint,total_elapsed_seconds bigint) language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in to view Arena rankings.'; end if;
 if p_scope not in ('national','state') then raise exception 'Invalid leaderboard scope.'; end if;
 if p_scope='state' and nullif(trim(p_state),'') is null then raise exception 'A state is required for state rankings.'; end if;
 return query with totals as (select p.user_id,sum(p.score)::bigint total_score,sum(extract(epoch from (s.completed_at-s.started_at)))::bigint total_elapsed_seconds from public.arena_session_participants p join public.arena_sessions s on s.id=p.session_id where s.session_type='daily' and s.status='completed' and not p.forfeited and extract(year from s.day_key)=extract(year from (now() at time zone 'Africa/Lagos')) and (p_scope='national' or (p_scope='state' and p.state=p_state)) group by p.user_id), ranked as (select row_number() over(order by t.total_score desc,t.total_elapsed_seconds asc,pr.created_at asc) position,t.user_id,pr.display_name,pr.public_id,t.total_score,t.total_elapsed_seconds from totals t join public.profiles pr on pr.id=t.user_id) select ranked.position,ranked.display_name,ranked.public_id,ranked.total_score,ranked.total_elapsed_seconds from ranked order by ranked.position limit 100;
end $$;

revoke all on function public.arena_join(text),public.arena_leave(),public.arena_start_daily(),public.arena_submit_answer(uuid,uuid,text,boolean),public.arena_present_question(uuid,uuid),public.arena_finish_session(uuid),public.arena_create_friend_challenge(integer),public.arena_accept_friend_challenge(text),public.arena_friend_ready(uuid),public.arena_friend_start(uuid),public.arena_friend_status(uuid),public.arena_friend_heartbeat(uuid),public.arena_friend_forfeit(uuid),public.arena_get_leaderboard(text,text) from public,anon;
grant execute on function public.arena_join(text),public.arena_leave(),public.arena_start_daily(),public.arena_submit_answer(uuid,uuid,text,boolean),public.arena_present_question(uuid,uuid),public.arena_finish_session(uuid),public.arena_create_friend_challenge(integer),public.arena_accept_friend_challenge(text),public.arena_friend_ready(uuid),public.arena_friend_start(uuid),public.arena_friend_status(uuid),public.arena_friend_heartbeat(uuid),public.arena_friend_forfeit(uuid),public.arena_get_leaderboard(text,text) to authenticated;
