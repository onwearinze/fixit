-- Final FixIt Arena Friend Challenge forfeiture settlement hardening.
-- Covers manual cancellation, creator cancellation before an opponent joins,
-- and automatic stale-opponent forfeiture from arena_friend_status().
-- Uses one internal settlement path for all cases.

begin;

create or replace function public.arena_friend_settle_forfeit(
  p_session_id uuid,
  p_forfeiter_id uuid,
  p_reason text default 'manual_forfeit'
)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_status text;
  v_settled_at timestamptz;
  v_opponent uuid;
  v_stake_count integer := 0;
  v_held_count integer := 0;
  v_refunded integer := 0;
begin
  if p_session_id is null or p_forfeiter_id is null then
    raise exception 'A challenge and forfeiting participant are required.';
  end if;

  perform pg_advisory_xact_lock(hashtext('arena-friend-forfeit:' || p_session_id::text));

  select s.status, s.friend_settled_at
    into v_status, v_settled_at
    from public.arena_sessions s
   where s.id = p_session_id
     and s.session_type = 'friend'
   for update;

  if not found then
    raise exception 'Friend challenge not found.';
  end if;

  if not exists (
    select 1 from public.arena_session_participants p
     where p.session_id = p_session_id
       and p.user_id = p_forfeiter_id
  ) then
    raise exception 'Forfeiting user is not a participant.';
  end if;

  if v_settled_at is not null then
    return jsonb_build_object(
      'settled', true, 'already_settled', true, 'status', v_status
    );
  end if;

  if v_status not in ('waiting', 'in_progress') then
    return jsonb_build_object('settled', false, 'status', v_status);
  end if;

  select p.user_id
    into v_opponent
    from public.arena_session_participants p
   where p.session_id = p_session_id
     and p.user_id <> p_forfeiter_id
   order by p.user_id
   limit 1
   for update;

  update public.arena_session_participants
     set forfeited = true
   where session_id = p_session_id
     and user_id = p_forfeiter_id;

  if v_status = 'waiting' then
    -- No winner before the coordinated match starts. Refund every stake
    -- actually held, including a sole creator stake if no opponent joined.
    insert into public.community_points_ledger(
      user_id, points, event_type, idempotency_key, details
    )
    select fs.user_id,
           fs.stake,
           'arena_friend_stake_return',
           'arena-forfeit-waiting-refund:' || p_session_id::text || ':' || fs.user_id::text,
           jsonb_build_object(
             'session_id', p_session_id,
             'reason', p_reason,
             'stake_refunded', fs.stake
           )
      from public.arena_friend_stakes fs
     where fs.session_id = p_session_id
       and fs.status = 'held'
    on conflict (idempotency_key) do nothing;

    get diagnostics v_refunded = row_count;

    update public.arena_friend_stakes
       set status = 'returned',
           settled_at = coalesce(settled_at, clock_timestamp())
     where session_id = p_session_id
       and status = 'held';

    update public.arena_sessions
       set status = 'forfeited',
           completed_at = coalesce(completed_at, clock_timestamp()),
           friend_settled_at = clock_timestamp()
     where id = p_session_id
       and friend_settled_at is null;

    return jsonb_build_object(
      'settled', true,
      'status', 'forfeited',
      'winner_user_id', null,
      'stakes_refunded', v_refunded,
      'reason', p_reason
    );
  end if;

  -- An in-progress match must have exactly two funded stakes and a live
  -- opponent. Abort atomically rather than silently losing escrow.
  select count(*)::integer,
         count(*) filter (where fs.status = 'held')::integer
    into v_stake_count, v_held_count
    from public.arena_friend_stakes fs
   where fs.session_id = p_session_id;

  if v_opponent is null or v_stake_count <> 2 or v_held_count <> 2 then
    raise exception 'In-progress challenge escrow is incomplete; settlement aborted.';
  end if;

  -- Winner receives 10.00: own 5.00 returned plus forfeiter's 5.00.
  -- Combined with the initial -5.00 stake debit, winner nets +5.00.
  insert into public.community_points_ledger(
    user_id, points, event_type, idempotency_key, details
  )
  values (
    v_opponent,
    10.00,
    'arena_friend_win',
    'arena-forfeit-win:' || p_session_id::text || ':' || v_opponent::text,
    jsonb_build_object(
      'session_id', p_session_id,
      'opponent', p_forfeiter_id,
      'reason', p_reason,
      'own_stake_returned', 5.00,
      'opponent_stake_won', 5.00
    )
  )
  on conflict (idempotency_key) do nothing;

  update public.arena_friend_stakes
     set status = case when user_id = v_opponent then 'won' else 'lost' end,
         settled_at = coalesce(settled_at, clock_timestamp())
   where session_id = p_session_id
     and status = 'held';

  update public.arena_sessions
     set status = 'forfeited',
         completed_at = coalesce(completed_at, clock_timestamp()),
         friend_settled_at = clock_timestamp()
   where id = p_session_id
     and friend_settled_at is null;

  perform public.fixit_award_qualifying_badges(v_opponent);
  perform public.fixit_award_qualifying_badges(p_forfeiter_id);

  return jsonb_build_object(
    'settled', true,
    'status', 'forfeited',
    'winner_user_id', v_opponent,
    'winner_credit', 10.00,
    'reason', p_reason
  );
end
$$;

-- The public RPC validates the caller, then delegates to the common settlement
-- function. A creator may cancel while waiting even if nobody has joined yet.
create or replace function public.arena_friend_forfeit(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in first.';
  end if;

  if not exists (
    select 1 from public.arena_session_participants p
     where p.session_id = p_session_id
       and p.user_id = v_uid
  ) then
    raise exception 'You are not a participant in this challenge.';
  end if;

  return public.arena_friend_settle_forfeit(
    p_session_id, v_uid, 'manual_forfeit'
  );
end
$$;

-- Automatic inactivity detection now calls the same settlement function.
-- It no longer merely flips the forfeited flag and strands the escrow.
create or replace function public.arena_friend_status(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_uid uuid := auth.uid();
  v_status text;
  v_both boolean := false;
  v_stale_opponent uuid;
  v_opponent_forfeited boolean := false;
begin
  if v_uid is null or not exists (
    select 1 from public.arena_session_participants p
     where p.session_id = p_session_id
       and p.user_id = v_uid
  ) then
    raise exception 'You are not a participant in this challenge.';
  end if;

  select s.status
    into v_status
    from public.arena_sessions s
   where s.id = p_session_id
     and s.session_type = 'friend';

  if not found then
    raise exception 'Friend challenge not found.';
  end if;

  if v_status = 'in_progress' then
    select p.user_id
      into v_stale_opponent
      from public.arena_session_participants p
     where p.session_id = p_session_id
       and p.user_id <> v_uid
       and not p.forfeited
       and p.answered_count < (
         select s.question_count
           from public.arena_sessions s
          where s.id = p_session_id
       )
       and coalesce(p.last_seen_at, p.ready_at, (
         select s.started_at from public.arena_sessions s where s.id = p_session_id
       ), (
         select s.created_at from public.arena_sessions s where s.id = p_session_id
       )) < clock_timestamp() - interval '15 seconds'
     order by p.user_id
     limit 1;

    if v_stale_opponent is not null then
      perform public.arena_friend_settle_forfeit(
        p_session_id, v_stale_opponent, 'automatic_inactivity_timeout'
      );
    end if;
  end if;

  select s.status
    into v_status
    from public.arena_sessions s
   where s.id = p_session_id;

  select count(*) = 2
    into v_both
    from public.arena_session_participants p
   where p.session_id = p_session_id
     and p.ready_at is not null
     and not p.forfeited;

  select exists (
    select 1
      from public.arena_session_participants p
     where p.session_id = p_session_id
       and p.user_id <> v_uid
       and p.forfeited
  ) into v_opponent_forfeited;

  return jsonb_build_object(
    'both_ready', coalesce(v_both, false),
    'opponent_forfeited', coalesce(v_opponent_forfeited, false),
    'status', v_status
  );
end
$$;

revoke all on function public.arena_friend_settle_forfeit(uuid,uuid,text)
  from public, anon, authenticated;
revoke all on function public.arena_friend_forfeit(uuid)
  from public, anon;
grant execute on function public.arena_friend_forfeit(uuid) to authenticated;
revoke all on function public.arena_friend_status(uuid)
  from public, anon;
grant execute on function public.arena_friend_status(uuid) to authenticated;

commit;
