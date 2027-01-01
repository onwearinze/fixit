-- Friend Challenge stakes use the full qualifying-points balance.
-- Peer-to-peer transfers intentionally use a narrower report-backed balance.

create or replace function public.arena_friend_hold_stake(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  u uuid := auth.uid();
  bal numeric(14,2);
begin
  if u is null then
    raise exception 'Sign in first.';
  end if;

  perform pg_advisory_xact_lock(hashtext('fixit-points:' || u::text));

  perform 1
  from public.arena_sessions
  where id = p_session_id
    and session_type = 'friend'
    and status = 'waiting'
  for update;

  if not found then
    raise exception 'Friend challenge is not waiting.';
  end if;

  if not exists (
    select 1
    from public.arena_session_participants
    where session_id = p_session_id
      and user_id = u
      and not forfeited
  ) then
    raise exception 'You are not an active participant.';
  end if;

  if exists (
    select 1
    from public.arena_friend_stakes
    where session_id = p_session_id
      and user_id = u
  ) then
    return jsonb_build_object('held', true, 'already_held', true);
  end if;

  -- Use the complete qualifying balance, not the narrower
  -- report-backed balance reserved for peer-to-peer transfers.
  bal := greatest(0, public.fixit_user_qualifying_points_decimal(u));

  if bal < 5.00 then
    raise exception 'Insufficient available qualifying points for the 5.00 stake.';
  end if;

  insert into public.community_points_ledger (
    user_id, points, event_type, idempotency_key, details
  )
  values (
    u,
    -5.00,
    'arena_friend_stake_out',
    'arena-stake-out:' || p_session_id::text || ':' || u::text,
    jsonb_build_object('session_id', p_session_id, 'stake', 5.00)
  )
  on conflict (idempotency_key) do nothing;

  insert into public.arena_friend_stakes (
    session_id, user_id, stake, status
  )
  values (p_session_id, u, 5.00, 'held');

  return jsonb_build_object(
    'held', true,
    'stake', 5.00,
    'available_after_stake', bal - 5.00
  );
end
$function$;
