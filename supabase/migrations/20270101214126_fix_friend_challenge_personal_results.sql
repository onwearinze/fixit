begin;

-- Equal scores are always a draw. Completion speed never decides the winner.
create or replace function public.arena_settle_friend_match(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  a public.arena_session_participants%rowtype;
  b public.arena_session_participants%rowtype;
  ta timestamptz;
  tb timestamptz;
  winner uuid;
  loser uuid;
begin
  perform pg_advisory_xact_lock(hashtext('arena-friend-settle:'||p_session_id::text));

  select * into a
  from public.arena_session_participants
  where session_id=p_session_id
  order by user_id limit 1 for update;

  select * into b
  from public.arena_session_participants
  where session_id=p_session_id and user_id<>a.user_id
  limit 1 for update;

  if a.user_id is null or b.user_id is null then
    raise exception 'Both players are required.';
  end if;

  if exists (
    select 1 from public.arena_sessions
    where id=p_session_id and friend_settled_at is not null
  ) then
    return jsonb_build_object('settled',true,'already_settled',true);
  end if;

  if a.answered_count <> (
       select question_count from public.arena_sessions where id=p_session_id
     )
     or b.answered_count <> (
       select question_count from public.arena_sessions where id=p_session_id
     ) then
    raise exception 'Both players must finish every question.';
  end if;

  select max(answered_at) into ta
  from public.arena_answers
  where session_id=p_session_id and user_id=a.user_id;

  select max(answered_at) into tb
  from public.arena_answers
  where session_id=p_session_id and user_id=b.user_id;

  if a.score>b.score then
    winner:=a.user_id;
    loser:=b.user_id;
  elsif b.score>a.score then
    winner:=b.user_id;
    loser:=a.user_id;
  end if;

  -- Draw: return both original stakes.
  if winner is null then
    insert into public.community_points_ledger(
      user_id,points,event_type,idempotency_key,details
    )
    values
      (a.user_id,5.00,'arena_friend_stake_return',
       'arena-draw-return:'||p_session_id::text||':'||a.user_id::text,
       jsonb_build_object('session_id',p_session_id,'result','draw')),
      (b.user_id,5.00,'arena_friend_stake_return',
       'arena-draw-return:'||p_session_id::text||':'||b.user_id::text,
       jsonb_build_object('session_id',p_session_id,'result','draw'))
    on conflict(idempotency_key) do nothing;

    update public.arena_friend_stakes
    set status='returned',settled_at=clock_timestamp()
    where session_id=p_session_id and status='held';

  else
    insert into public.community_points_ledger(
      user_id,points,event_type,idempotency_key,details
    )
    values (
      winner,10.00,'arena_friend_win',
      'arena-friend-win:'||p_session_id::text||':'||winner::text,
      jsonb_build_object('session_id',p_session_id,'result','won')
    )
    on conflict(idempotency_key) do nothing;

    update public.arena_friend_stakes
    set status=case when user_id=winner then 'won' else 'lost' end,
        settled_at=clock_timestamp()
    where session_id=p_session_id and status='held';
  end if;

  update public.arena_sessions
  set status='completed',
      completed_at=coalesce(completed_at,clock_timestamp()),
      friend_settled_at=clock_timestamp()
  where id=p_session_id;

  perform public.fixit_award_qualifying_badges(a.user_id);
  perform public.fixit_award_qualifying_badges(b.user_id);

  return jsonb_build_object(
    'settled',true,
    'draw',winner is null,
    'winner_user_id',winner,
    'player_a_score',a.score,
    'player_b_score',b.score,
    'player_a_finished_at',ta,
    'player_b_finished_at',tb
  );
end
$$;

-- Return only the authenticated player's own score and outcome.
-- The opponent's score and identity are never included in this response.
create or replace function public.arena_friend_personal_result(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  u uuid:=auth.uid();
  own_score integer;
  other_score integer;
  own_finished_at timestamptz;
  other_finished_at timestamptz;
  total_questions integer;
  match_status text;
  outcome text;
  speed_result text;
begin
  if u is null then raise exception 'Sign in first.'; end if;

  select s.status,s.question_count
  into match_status,total_questions
  from public.arena_sessions s
  where s.id=p_session_id and s.session_type='friend';

  if not found then raise exception 'Match unavailable.'; end if;

  if not exists (
    select 1 from public.arena_session_participants p
    where p.session_id=p_session_id and p.user_id=u
  ) then
    raise exception 'Not a participant.';
  end if;

  if match_status<>'completed' then
    return jsonb_build_object('status',match_status);
  end if;

  select p.score into own_score
  from public.arena_session_participants p
  where p.session_id=p_session_id and p.user_id=u;

  select p.score into other_score
  from public.arena_session_participants p
  where p.session_id=p_session_id and p.user_id<>u
  limit 1;

  select max(a.answered_at) into own_finished_at
  from public.arena_answers a
  where a.session_id=p_session_id and a.user_id=u;

  select max(a.answered_at) into other_finished_at
  from public.arena_answers a
  where a.session_id=p_session_id and a.user_id<>u;

  outcome:=case
    when own_score>other_score then 'won'
    when own_score<other_score then 'lost'
    else 'draw'
  end;

  speed_result:=case
    when date_trunc('milliseconds',own_finished_at)
       < date_trunc('milliseconds',other_finished_at) then 'faster'
    when date_trunc('milliseconds',own_finished_at)
       > date_trunc('milliseconds',other_finished_at) then 'slower'
    else 'same_time'
  end;

  return jsonb_build_object(
    'status','completed',
    'result',outcome,
    'score',coalesce(own_score,0),
    'total',total_questions,
    'speed',speed_result
  );
end
$$;

revoke all on function public.arena_friend_personal_result(uuid) from public,anon;
grant execute on function public.arena_friend_personal_result(uuid) to authenticated;

-- Remove the opponent score from the round-state response as well.
create or replace function public.arena_friend_round_state(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  u uuid:=auth.uid();
  payload jsonb;
  idx integer;
begin
  if u is null then raise exception 'Sign in first.'; end if;

  if not exists (
    select 1 from public.arena_session_participants p
    where p.session_id=p_session_id and p.user_id=u
  ) then
    raise exception 'Not a participant.';
  end if;

  payload:=public.arena_friend_round_state_before_reload_fix(p_session_id);
  idx:=coalesce((payload->>'index')::integer,0);

  return (payload-'opponent_score') || jsonb_build_object(
    'already_answered',exists(
      select 1 from public.arena_answers
      where session_id=p_session_id and user_id=u and question_index=idx
    ),
    'my_answer',(
      select answer from public.arena_answers
      where session_id=p_session_id and user_id=u and question_index=idx
    ),
    'my_timed_out',coalesce((
      select timed_out from public.arena_answers
      where session_id=p_session_id and user_id=u and question_index=idx
    ),false)
  );
end
$$;

revoke all on function public.arena_friend_round_state(uuid) from public,anon;
grant execute on function public.arena_friend_round_state(uuid) to authenticated;

commit;
