-- FixIt Arena corrective migration 2.
-- Fixes deterministic friend-match start ownership and duplicate question IDs
-- in the Daily-Challenge-qualified friend pool. Arena-only changes.

create or replace function public.arena_friend_ready(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_uid uuid := auth.uid();
  v_status text;
  v_count integer;
begin
  if v_uid is null then raise exception 'Sign in first.'; end if;

  select s.status into v_status
    from public.arena_sessions s
   where s.id=p_session_id and s.session_type='friend'
   for update;
  if not found or v_status <> 'waiting' then
    raise exception 'This friend challenge is no longer waiting.';
  end if;

  update public.arena_session_participants
     set ready_at=coalesce(ready_at,now()), last_seen_at=now()
   where session_id=p_session_id and user_id=v_uid and not forfeited;
  if not found then raise exception 'You are not an active participant in this challenge.'; end if;

  select count(*) into v_count
    from public.arena_session_participants
   where session_id=p_session_id and ready_at is not null and not forfeited;

  return jsonb_build_object('both_ready',v_count=2,'status','waiting');
end;
$$;

create or replace function public.arena_friend_start(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_uid uuid := auth.uid();
  v_s public.arena_sessions%rowtype;
  v_owner public.arena_session_participants%rowtype;
  v_guest public.arena_session_participants%rowtype;
  v_pool_track text;
  v_ids uuid[];
begin
  if v_uid is null then raise exception 'Sign in first.'; end if;

  -- Lock the session first so concurrent start attempts serialize.
  select * into v_s
    from public.arena_sessions
   where id=p_session_id and session_type='friend'
   for update;
  if not found or v_s.status <> 'waiting' then
    raise exception 'Friend challenge is not waiting.';
  end if;

  -- Owner identity is explicit; ready_at ordering must not decide who owns the match.
  select * into v_owner
    from public.arena_session_participants
   where session_id=p_session_id and user_id=v_s.owner_id
   for update;
  select * into v_guest
    from public.arena_session_participants
   where session_id=p_session_id and user_id<>v_s.owner_id
   order by user_id
   limit 1
   for update;

  if v_uid <> v_s.owner_id then
    raise exception 'Only the challenge creator can start the match.';
  end if;
  if v_owner.user_id is null or v_guest.user_id is null
     or v_owner.forfeited or v_guest.forfeited
     or v_owner.ready_at is null or v_guest.ready_at is null then
    raise exception 'Both players must be ready before the match starts.';
  end if;

  if v_owner.track='hybrid' and v_guest.track<>'hybrid' then
    v_pool_track:=v_guest.track;
  elsif v_guest.track='hybrid' and v_owner.track<>'hybrid' then
    v_pool_track:=v_owner.track;
  else
    v_pool_track:=v_owner.track;
  end if;

  -- DISTINCT is essential: one question may have a usage row in more than one year.
  if v_pool_track='art' then
    select array_agg(question_id order by random()) into v_ids
      from (
        select distinct u.question_id
          from public.arena_daily_question_usage u
          join public.arena_questions q on q.id=u.question_id
         where q.is_active and q.category in ('art','history','current_affairs')
      ) eligible;
  elsif v_pool_track='science' then
    select array_agg(question_id order by random()) into v_ids
      from (
        select distinct u.question_id
          from public.arena_daily_question_usage u
          join public.arena_questions q on q.id=u.question_id
         where q.is_active and q.category in ('science','history','current_affairs')
      ) eligible;
  else
    select array_agg(question_id order by random()) into v_ids
      from (
        select distinct u.question_id
          from public.arena_daily_question_usage u
          join public.arena_questions q on q.id=u.question_id
         where q.is_active
      ) eligible;
  end if;

  if coalesce(cardinality(v_ids),0) < v_s.question_count then
    raise exception 'Not enough distinct questions have passed through Daily Challenge for this friend match length.';
  end if;

  select array_agg(question_id order by random()) into v_ids
    from (
      select unnest(v_ids) as question_id
      limit v_s.question_count
    ) chosen;

  update public.arena_sessions
     set question_ids=v_ids, status='in_progress', started_at=now()
   where id=p_session_id and status='waiting';
  if not found then raise exception 'Friend challenge could not be started. Please retry.'; end if;

  update public.arena_session_participants
     set current_index=0, question_presented_at=null, last_seen_at=now()
   where session_id=p_session_id;

  return jsonb_build_object(
    'session',jsonb_build_object(
      'id',p_session_id,'status','in_progress','track',v_pool_track,
      'question_count',v_s.question_count,'current_index',0,'started_at',now()
    ),
    'question_ids',v_ids
  );
end;
$$;

revoke all on function public.arena_friend_ready(uuid) from public, anon;
revoke all on function public.arena_friend_start(uuid) from public, anon;
grant execute on function public.arena_friend_ready(uuid) to authenticated;
grant execute on function public.arena_friend_start(uuid) to authenticated;
