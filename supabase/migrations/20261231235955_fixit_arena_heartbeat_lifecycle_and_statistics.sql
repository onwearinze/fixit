-- FixIt Arena final lifecycle closure: serialized heartbeat/forfeit decisions,
-- abandoned waiting-room cancellation/expiry, safe exit, idempotent start,
-- immediate badge refresh for annual credits, and reload answer recovery.
-- Apply after 20261231235945_fixit_arena_final_forfeit_settlement.sql.
begin;

-- Shared row lock is the arbitration point for heartbeat versus stale detection.
-- A heartbeat that wins the lock refreshes last_seen_at before status can inspect it;
-- if status wins, it settles the forfeit before a late heartbeat can be accepted.
create or replace function public.arena_friend_heartbeat(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); s public.arena_sessions%rowtype;
begin
 if u is null then raise exception 'Sign in first.'; end if;
 perform pg_advisory_xact_lock(hashtext('arena-friend-forfeit:'||p_session_id::text));
 select * into s from public.arena_sessions where id=p_session_id and session_type='friend' for update;
 if not found or s.status not in ('waiting','in_progress') or s.friend_settled_at is not null then
   raise exception 'This Friend Challenge is no longer active.';
 end if;
 update public.arena_session_participants set last_seen_at=clock_timestamp()
  where session_id=p_session_id and user_id=u and not forfeited;
 if not found then raise exception 'Not an active participant.'; end if;
 return jsonb_build_object('ok',true,'server_time',clock_timestamp());
end $$;

-- Status polling also performs expiry and inactivity decisions under the same
-- session-row lock used by heartbeat. Five minutes is the inactivity threshold.
create or replace function public.arena_friend_status(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); s public.arena_sessions%rowtype; stale uuid; both boolean; opp_forfeited boolean; last_activity timestamptz; final_status text;
begin
 if u is null then raise exception 'Sign in first.'; end if;
 perform pg_advisory_xact_lock(hashtext('arena-friend-forfeit:'||p_session_id::text));
 select * into s from public.arena_sessions where id=p_session_id and session_type='friend' for update;
 if not found or not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=u) then
   raise exception 'You are not a participant in this challenge.';
 end if;
 if s.status='waiting' then
   select greatest(s.created_at,coalesce(max(coalesce(p.last_seen_at,p.ready_at)),s.created_at)) into last_activity
    from public.arena_session_participants p where p.session_id=p_session_id;
   if clock_timestamp()>=last_activity+interval '30 minutes' then
     perform public.arena_friend_settle_forfeit(p_session_id,u,'waiting_challenge_expired_30m');
   end if;
 elsif s.status='in_progress' then
   select p.user_id into stale from public.arena_session_participants p
    where p.session_id=p_session_id and p.user_id<>u and not p.forfeited
      and p.answered_count<s.question_count
      and coalesce(p.last_seen_at,p.ready_at,s.started_at,s.created_at)<clock_timestamp()-interval '5 minutes'
    order by p.user_id limit 1 for update;
   if stale is not null then
     perform public.arena_friend_settle_forfeit(p_session_id,stale,'automatic_inactivity_timeout_5m');
   end if;
 end if;
 select status into final_status from public.arena_sessions where id=p_session_id;
 select count(*)=2 into both from public.arena_session_participants where session_id=p_session_id and ready_at is not null and not forfeited;
 select exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id<>u and forfeited) into opp_forfeited;
 return jsonb_build_object('both_ready',coalesce(both,false),'opponent_forfeited',coalesce(opp_forfeited,false),'status',final_status);
end $$;

-- Waiting-room cancellation by the other participant is allowed after five
-- minutes without activity from the abandoned participant. The common forfeit
-- settlement refunds every stake actually held; it never awards a winner.
create or replace function public.arena_friend_cancel_abandoned(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); s public.arena_sessions%rowtype; abandoned uuid; last_seen timestamptz;
begin
 if u is null then raise exception 'Sign in first.'; end if;
 perform pg_advisory_xact_lock(hashtext('arena-friend-forfeit:'||p_session_id::text));
 select * into s from public.arena_sessions where id=p_session_id and session_type='friend' for update;
 if not found or s.status<>'waiting' then raise exception 'Only a waiting challenge can be cancelled this way.'; end if;
 if not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=u) then
   raise exception 'You are not a participant.';
 end if;
 select p.user_id,coalesce(p.last_seen_at,p.ready_at,s.created_at) into abandoned,last_seen
  from public.arena_session_participants p where p.session_id=p_session_id and p.user_id<>u limit 1 for update;
 if abandoned is null then
   if s.owner_id<>u then raise exception 'The challenge owner has not joined.'; end if;
   if clock_timestamp()<coalesce(last_seen,s.created_at)+interval '30 minutes' then raise exception 'A challenge with no opponent expires 30 minutes after the last activity.'; end if;
   return public.arena_friend_settle_forfeit(p_session_id,u,'waiting_challenge_expired_30m');
 end if;
 if last_seen>=clock_timestamp()-interval '5 minutes' then
   raise exception 'Your opponent has not been inactive for five minutes yet.';
 end if;
 return public.arena_friend_settle_forfeit(p_session_id,abandoned,'opponent_cancelled_after_5m_abandonment');
end $$;

-- Safe Arena exit: settle an active/waiting Friend Challenge before deactivating
-- membership. Daily attempts remain governed by their existing completion rules.
create or replace function public.arena_leave()
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); active_session uuid; result jsonb;
begin
 if u is null then raise exception 'Sign in first.'; end if;
 select s.id into active_session from public.arena_sessions s
  join public.arena_session_participants p on p.session_id=s.id
  where p.user_id=u and s.session_type='friend' and s.status in ('waiting','in_progress')
  order by coalesce(s.started_at,s.created_at) desc limit 1;
 if active_session is not null then
   result:=public.arena_friend_settle_forfeit(active_session,u,'left_fixit_arena');
 end if;
 update public.arena_members set is_active=false,updated_at=clock_timestamp() where user_id=u;
 return jsonb_build_object('left',true,'friend_challenge_settlement',result);
end $$;

-- Preserve the existing start implementation, but make retries return the
-- already-started session instead of raising a misleading "not waiting" error.
alter function public.arena_friend_start(uuid) rename to arena_friend_start_once;
create or replace function public.arena_friend_start(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.arena_sessions%rowtype; ids uuid[]; u uuid:=auth.uid();
begin
 if u is null then raise exception 'Sign in first.'; end if;
 select * into s from public.arena_sessions where id=p_session_id and session_type='friend' for update;
 if not found then raise exception 'Friend Challenge not found.'; end if;
 if not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=u and not forfeited) then
   raise exception 'You are not an active participant.';
 end if;
 if s.status='in_progress' then
   return jsonb_build_object('session',jsonb_build_object('id',s.id,'status',s.status,'track',s.track,
     'question_count',s.question_count,'current_index',s.shared_round_index,'started_at',s.started_at),
     'question_ids',s.question_ids,'already_started',true);
 end if;
 if s.status<>'waiting' then raise exception 'Friend Challenge is no longer waiting.'; end if;
 return public.arena_friend_start_once(p_session_id);
end $$;

-- Reload recovery: augment the existing authoritative shared-round response
-- with whether this participant has already answered the current round.
alter function public.arena_friend_round_state(uuid) rename to arena_friend_round_state_before_reload_fix;
create or replace function public.arena_friend_round_state(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); payload jsonb; idx integer;
begin
 if u is null then raise exception 'Sign in first.'; end if;
 payload:=public.arena_friend_round_state_before_reload_fix(p_session_id);
 idx:=coalesce((payload->>'index')::integer,0);
 return payload || jsonb_build_object(
   'already_answered',exists(select 1 from public.arena_answers where session_id=p_session_id and user_id=u and question_index=idx),
   'my_answer',(select answer from public.arena_answers where session_id=p_session_id and user_id=u and question_index=idx),
   'my_timed_out',coalesce((select timed_out from public.arena_answers where session_id=p_session_id and user_id=u and question_index=idx),false)
 );
end $$;

-- Annual payout credits should immediately trigger permanent badge progression.
create or replace function public.arena_refresh_badges_after_annual_payout()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.event_type='arena_annual_payout' and new.points>0 then
   perform public.fixit_award_qualifying_badges(new.user_id);
 end if;
 return new;
end $$;
drop trigger if exists arena_annual_payout_badge_refresh on public.community_points_ledger;
create trigger arena_annual_payout_badge_refresh after insert on public.community_points_ledger
for each row when (new.event_type='arena_annual_payout')
execute function public.arena_refresh_badges_after_annual_payout();


-- Server-side expiry runs every minute when pg_cron is installed. Status polling
-- remains a fallback, so expiry is still enforced when cron is unavailable.
create or replace function public.arena_expire_waiting_challenges()
returns integer language plpgsql security definer set search_path='' as $$
declare r record; n integer:=0;
begin
 for r in select id,owner_id from public.arena_sessions
   where session_type='friend' and status='waiting'
     and created_at<=clock_timestamp()-interval '30 minutes'
     and not exists(select 1 from public.arena_session_participants p where p.session_id=arena_sessions.id
       and coalesce(p.last_seen_at,p.ready_at,arena_sessions.created_at)>clock_timestamp()-interval '30 minutes')
   order by created_at limit 200
 loop
   perform public.arena_friend_settle_forfeit(r.id,r.owner_id,'waiting_challenge_expired_30m');
   n:=n+1;
 end loop;
 return n;
end $$;
revoke all on function public.arena_expire_waiting_challenges() from public,anon,authenticated;
grant execute on function public.arena_expire_waiting_challenges() to service_role;
do $$
begin
 if exists(select 1 from pg_extension where extname='pg_cron') then
   if not exists(select 1 from cron.job where jobname='fixit-arena-expire-waiting-challenges') then
     perform cron.schedule('fixit-arena-expire-waiting-challenges','* * * * *',
       'select public.arena_expire_waiting_challenges();');
   end if;
 end if;
exception when undefined_table or undefined_function or invalid_schema_name then
 null; -- status polling enforces the same 30-minute expiry as a fallback.
end $$;

-- Permissions: SECURITY DEFINER RPCs are never left executable by PUBLIC.
revoke all on function public.arena_friend_heartbeat(uuid) from public,anon;
grant execute on function public.arena_friend_heartbeat(uuid) to authenticated;
revoke all on function public.arena_friend_status(uuid) from public,anon;
grant execute on function public.arena_friend_status(uuid) to authenticated;
revoke all on function public.arena_friend_cancel_abandoned(uuid) from public,anon;
grant execute on function public.arena_friend_cancel_abandoned(uuid) to authenticated;
revoke all on function public.arena_leave() from public,anon;
grant execute on function public.arena_leave() to authenticated;
revoke all on function public.arena_friend_start(uuid) from public,anon;
grant execute on function public.arena_friend_start(uuid) to authenticated;
revoke all on function public.arena_friend_start_once(uuid) from public,anon,authenticated;
revoke all on function public.arena_friend_round_state(uuid) from public,anon;
grant execute on function public.arena_friend_round_state(uuid) to authenticated;
revoke all on function public.arena_friend_round_state_before_reload_fix(uuid) from public,anon,authenticated;
revoke all on function public.arena_refresh_badges_after_annual_payout() from public,anon,authenticated;
commit;
