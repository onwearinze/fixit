-- FixIt Arena: settle held Friend Challenge stakes on cancellation/forfeiture.
-- Waiting cancellation refunds every stake that was actually held.
-- In-progress forfeiture awards the full 10.00 escrow to the remaining player.
-- All writes are serialized and idempotent.

begin;

create or replace function public.arena_friend_forfeit(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_uid uuid := auth.uid();
  v_status text;
  v_settled_at timestamptz;
  v_opponent uuid;
  v_stake_count integer;
  v_held_count integer;
  v_refund_count integer := 0;
begin
  if v_uid is null then
    raise exception 'Sign in first.';
  end if;

  -- Serialize forfeiture against start, answer, and other settlement calls.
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
    select 1
      from public.arena_session_participants p
     where p.session_id = p_session_id
       and p.user_id = v_uid
  ) then
    raise exception 'You are not a participant in this challenge.';
  end if;

  -- A repeated request after settlement must never post another ledger entry.
  if v_settled_at is not null then
    return jsonb_build_object(
      'forfeited', true,
      'already_settled', true,
      'status', v_status
    );
  end if;

  if v_status not in ('waiting', 'in_progress') then
    raise exception 'This challenge can no longer be forfeited.';
  end if;

  select p.user_id
    into v_opponent
    from public.arena_session_participants p
   where p.session_id = p_session_id
     and p.user_id <> v_uid
   order by p.user_id
   limit 1
   for update;

  if v_opponent is null then
    raise exception 'The opposing player could not be found.';
  end if;

  select count(*)::integer,
         count(*) filter (where fs.status = 'held')::integer
    into v_stake_count, v_held_count
    from public.arena_friend_stakes fs
   where fs.session_id = p_session_id;

  update public.arena_session_participants
     set forfeited = true
   where session_id = p_session_id
     and user_id = v_uid
     and not forfeited;

  if v_status = 'waiting' then
    -- Before the match starts, no player wins. Return only stakes actually held;
    -- this also handles cancellation after one player staked but before the other.
    insert into public.community_points_ledger(
      user_id, points, event_type, idempotency_key, details
    )
    select fs.user_id,
           fs.stake,
           'arena_friend_stake_return',
           'arena-forfeit-waiting-refund:' || p_session_id::text || ':' || fs.user_id::text,
           jsonb_build_object(
             'session_id', p_session_id,
             'reason', 'waiting_challenge_cancelled',
             'stake_refunded', fs.stake
           )
      from public.arena_friend_stakes fs
     where fs.session_id = p_session_id
       and fs.status = 'held'
    on conflict (idempotency_key) do nothing;

    get diagnostics v_refund_count = row_count;

    update public.arena_friend_stakes
       set status = 'returned', settled_at = clock_timestamp()
     where session_id = p_session_id
       and status = 'held';

    update public.arena_sessions
       set status = 'forfeited',
           completed_at = coalesce(completed_at, clock_timestamp()),
           friend_settled_at = clock_timestamp()
     where id = p_session_id
       and friend_settled_at is null;

    return jsonb_build_object(
      'forfeited', true,
      'status', 'forfeited',
      'winner_user_id', null,
      'stakes_refunded', v_held_count,
      'settled', true
    );
  end if;

  -- Once a match has started both players must have funded the 10.00 escrow.
  if v_stake_count <> 2 or v_held_count <> 2 then
    raise exception 'Friend challenge escrow is incomplete; refusing to settle points.';
  end if;

  -- The non-forfeiting player receives 10.00: their own 5.00 is returned and
  -- the forfeiter's 5.00 is won. Combined with each initial -5.00 debit,
  -- this produces the agreed net +5.00 for the winner and -5.00 for the loser.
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
      'opponent', v_uid,
      'result', 'opponent_forfeited',
      'own_stake_returned', 5.00,
      'opponent_stake_won', 5.00
    )
  )
  on conflict (idempotency_key) do nothing;

  update public.arena_friend_stakes
     set status = case when user_id = v_opponent then 'won' else 'lost' end,
         settled_at = clock_timestamp()
   where session_id = p_session_id
     and status = 'held';

  update public.arena_sessions
     set status = 'forfeited',
         completed_at = coalesce(completed_at, clock_timestamp()),
         friend_settled_at = clock_timestamp()
   where id = p_session_id
     and friend_settled_at is null;

  perform public.fixit_award_qualifying_badges(v_opponent);
  perform public.fixit_award_qualifying_badges(v_uid);

  return jsonb_build_object(
    'forfeited', true,
    'status', 'forfeited',
    'winner_user_id', v_opponent,
    'settled', true,
    'winner_credit', 10.00
  );
end
$$;

revoke all on function public.arena_friend_forfeit(uuid) from public, anon;
grant execute on function public.arena_friend_forfeit(uuid) to authenticated;

commit;
