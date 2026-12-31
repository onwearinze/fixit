-- FixIt Arena shared reward economy, synchronised friend rounds and annual pools.
-- Target: feature/fixit-arena. Apply after the existing Arena migrations.
-- This migration intentionally does not schedule itself or touch production.

begin;

-- 1. One shared FixIt currency with exact two-decimal storage.
alter table public.community_points_ledger
  alter column points type numeric(14,2) using points::numeric(14,2);

do $$
begin
  if to_regclass('private.fixit_reward_history') is not null then
    execute 'alter table private.fixit_reward_history alter column points type numeric(14,2) using points::numeric(14,2)';
  end if;
end $$;

-- Keep badge history precise; thresholds remain whole-point values.
alter table public.community_badges_earned
  alter column qualifying_points_at_award type numeric(14,2)
    using qualifying_points_at_award::numeric(14,2);

-- The ledger idempotency key is the single-write guard for all Arena credits/debits.
create unique index if not exists community_points_ledger_idempotency_key_uidx
  on public.community_points_ledger(idempotency_key);

-- Reward ledger events and auditable pool accounting.
create table if not exists public.arena_reward_pools (
  pool_year integer not null,
  pool_scope text not null check (pool_scope in ('national','state')),
  state_name text not null default '',
  amount numeric(14,2) not null default 0 check (amount >= 0),
  distributed_amount numeric(14,2) not null default 0 check (distributed_amount >= 0),
  status text not null default 'open' check (status in ('open','settled')),
  settled_at timestamptz,
  primary key(pool_year,pool_scope,state_name),
  check ((pool_scope='national' and state_name='') or (pool_scope='state' and state_name<>''))
);
create table if not exists public.arena_reward_pool_contributions (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  day_key date not null,
  state_name text not null,
  national_amount numeric(14,2) not null check (national_amount >= 0),
  state_amount numeric(14,2) not null check (state_amount >= 0),
  correct_answers smallint not null check (correct_answers between 0 and 15),
  session_id uuid not null unique references public.arena_sessions(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table if not exists public.arena_friend_stakes (
  session_id uuid not null references public.arena_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  stake numeric(14,2) not null default 5.00 check (stake=5.00),
  status text not null check (status in ('held','returned','lost','won')),
  held_at timestamptz not null default now(),
  settled_at timestamptz,
  primary key(session_id,user_id)
);
create table if not exists public.arena_reward_settlements (
  settlement_key text primary key,
  session_id uuid references public.arena_sessions(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  amount numeric(14,2) not null,
  created_at timestamptz not null default now()
);
create table if not exists public.arena_annual_payouts (
  pool_year integer not null,
  pool_scope text not null check (pool_scope in ('national','state')),
  state_name text not null default '',
  user_id uuid not null references auth.users(id) on delete restrict,
  rank smallint not null check (rank between 1 and 25),
  percentage numeric(12,8) not null,
  amount numeric(14,2) not null,
  created_at timestamptz not null default now(),
  primary key(pool_year,pool_scope,state_name,user_id),
  unique(pool_year,pool_scope,state_name,rank)
);

alter table public.arena_reward_pools enable row level security;
alter table public.arena_reward_pool_contributions enable row level security;
alter table public.arena_friend_stakes enable row level security;
alter table public.arena_reward_settlements enable row level security;
alter table public.arena_annual_payouts enable row level security;
revoke all on public.arena_reward_pools,public.arena_reward_pool_contributions,
  public.arena_friend_stakes,public.arena_reward_settlements,public.arena_annual_payouts
  from public,anon,authenticated;

-- Shared round cursor: only the server advances it.
alter table public.arena_sessions
  add column if not exists shared_round_index integer not null default 0,
  add column if not exists shared_round_presented_at timestamptz,
  add column if not exists friend_settled_at timestamptz;

-- Decimal qualifying points include net Arena activity; civic leaderboard functions
-- must continue to use their existing civic-only sources and not this badge total.
create or replace function public.fixit_user_qualifying_points_decimal(p_user_id uuid)
returns numeric(14,2)
language sql stable security definer set search_path=''
as $$
  with lots as (
    select l.report_id,
      case
        when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
        when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
        else coalesce(l.details->>'origin_event_type',l.event_type)
      end as origin_event_type,
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) as origin_user_id,
      sum(l.points)::numeric(14,2) as amount
    from public.community_points_ledger l
    where l.user_id=p_user_id and l.report_id is not null
    group by l.report_id,
      case
        when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
        when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
        else coalesce(l.details->>'origin_event_type',l.event_type)
      end,
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
  ), report_points as (
    select greatest(coalesce(sum(case
      when n.status::text in ('verified','verified_qualified') then lots.amount
      when n.status::text='rejected' and lots.origin_event_type='challenge_submitted'
        and exists(select 1 from public.need_votes v where v.need_id=n.id
          and v.user_id=lots.origin_user_id and v.vote::text='challenge') then lots.amount
      else 0 end),0),0)::numeric(14,2) as amount
    from lots join public.needs n on n.id=lots.report_id
  ), other_points as (
    select coalesce(sum(points),0)::numeric(14,2) as amount
    from public.community_points_ledger
    where user_id=p_user_id and event_type in (
      'referral_qualified','referral_revoked','poll_vote','daily_visit','christmas_bonus',
      'main_streak_milestone','power_streak_milestone','daily_civic_task',
      'arena_daily_award','arena_friend_stake_out','arena_friend_stake_return',
      'arena_friend_win','arena_friend_loss','arena_annual_payout'
    )
  )
  select (select amount from report_points)+(select amount from other_points);
$$;
revoke all on function public.fixit_user_qualifying_points_decimal(uuid) from public,anon,authenticated;

-- Friend stake helper: each player stakes 5.00 before match starts. Ledger debit is
-- paired with the held stake row and idempotency key; no client can write ledger rows.
create or replace function public.arena_friend_hold_stake(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); n integer;
begin
 if u is null then raise exception 'Sign in first.'; end if;
 perform 1 from public.arena_sessions where id=p_session_id and session_type='friend' and status='waiting' for update;
 if not found then raise exception 'Friend challenge is not waiting.'; end if;
 if not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=u and not forfeited) then
   raise exception 'You are not an active participant.';
 end if;
 if exists(select 1 from public.arena_friend_stakes where session_id=p_session_id and user_id=u) then
   return jsonb_build_object('held',true,'already_held',true);
 end if;
 if (select coalesce(sum(points),0) from public.community_points_ledger where user_id=u) < 5 then
   raise exception 'You need at least 5.00 available qualifying points to stake.';
 end if;
 insert into public.community_points_ledger(user_id,points,event_type,idempotency_key,details)
 values(u,-5.00,'arena_friend_stake_out','arena-stake-out:'||p_session_id::text||':'||u::text,
   jsonb_build_object('session_id',p_session_id,'stake',5.00));
 insert into public.arena_friend_stakes(session_id,user_id,stake,status)
 values(p_session_id,u,5.00,'held');
 return jsonb_build_object('held',true,'stake',5.00);
end $$;

-- NOTE: The point-balance check above is deliberately followed by a transaction-level
-- advisory lock to serialize competing stake requests.
create or replace function public.arena_friend_hold_stake(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); bal numeric(14,2);
begin
 if u is null then raise exception 'Sign in first.'; end if;
 perform pg_advisory_xact_lock(hashtext('arena-stake:'||u::text));
 perform 1 from public.arena_sessions where id=p_session_id and session_type='friend' and status='waiting' for update;
 if not found then raise exception 'Friend challenge is not waiting.'; end if;
 if not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=u and not forfeited) then raise exception 'Not a participant.'; end if;
 if exists(select 1 from public.arena_friend_stakes where session_id=p_session_id and user_id=u) then return jsonb_build_object('held',true,'already_held',true); end if;
 select coalesce(sum(points),0) into bal from public.community_points_ledger where user_id=u;
 if bal<5.00 then raise exception 'Insufficient available points for the 5.00 stake.'; end if;
 insert into public.community_points_ledger(user_id,points,event_type,idempotency_key,details)
 values(u,-5.00,'arena_friend_stake_out','arena-stake-out:'||p_session_id::text||':'||u::text,jsonb_build_object('session_id',p_session_id));
 insert into public.arena_friend_stakes(session_id,user_id,stake,status) values(p_session_id,u,5.00,'held');
 return jsonb_build_object('held',true,'stake',5.00);
end $$;

-- Enforce escrow at the database boundary, not only in the client.
create or replace function public.arena_require_friend_stakes_before_start()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if old.session_type='friend' and old.status='waiting' and new.status='in_progress' then
   if (select count(*) from public.arena_friend_stakes
       where session_id=new.id and status='held') <> 2 then
     raise exception 'Both players must lock their 5.00 qualifying-point stakes before the match starts.';
   end if;
 end if;
 return new;
end $$;
drop trigger if exists arena_require_friend_stakes_before_start on public.arena_sessions;
create trigger arena_require_friend_stakes_before_start
before update of status on public.arena_sessions
for each row execute function public.arena_require_friend_stakes_before_start();

-- Shared round state for friend matches. Each participant receives the same
-- question id, index and server-side deadline; score remains per participant.
create or replace function public.arena_friend_round_state(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); s public.arena_sessions%rowtype; idx integer; qid uuid; presented timestamptz;
begin
 if u is null then raise exception 'Sign in first.'; end if;
 select * into s from public.arena_sessions where id=p_session_id and session_type='friend' for update;
 if not found or s.status not in ('in_progress','completed','forfeited') then raise exception 'Match unavailable.'; end if;
 if not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=u) then raise exception 'Not a participant.'; end if;
 idx:=least(s.shared_round_index,s.question_count);
 qid:=s.question_ids[idx+1];
 if idx<s.question_count and s.shared_round_presented_at is null then
   update public.arena_sessions set shared_round_presented_at=now() where id=p_session_id;
   s.shared_round_presented_at:=now();
 end if;
 return jsonb_build_object('index',idx,'question_id',qid,'presented_at',s.shared_round_presented_at,
   'remaining_seconds',greatest(0,ceil(50-extract(epoch from(now()-s.shared_round_presented_at)))::integer),
   'status',s.status);
end $$;

-- Each player submits once for the current shared round. Advancing is atomic:
-- the next question is not presented until both answers or timeouts are recorded.
create or replace function public.arena_friend_submit_answer(
 p_session_id uuid,p_question_id uuid,p_answer text,p_timed_out boolean default false
) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); s public.arena_sessions%rowtype; idx integer; present timestamptz;
 correct text; isright boolean; done integer; score_now integer;
begin
 if u is null then raise exception 'Sign in first.'; end if;
 select * into s from public.arena_sessions where id=p_session_id and session_type='friend' and status='in_progress' for update;
 if not found then raise exception 'Match is not active.'; end if;
 if not exists(select 1 from public.arena_session_participants where session_id=p_session_id and user_id=u and not forfeited) then raise exception 'Not an active participant.'; end if;
 idx:=s.shared_round_index;
 if s.question_ids[idx+1] is distinct from p_question_id then raise exception 'Question mismatch.'; end if;
 present:=s.shared_round_presented_at;
 if present is null then update public.arena_sessions set shared_round_presented_at=now() where id=p_session_id returning shared_round_presented_at into present; end if;
 if p_timed_out and now()<present+interval '50 seconds' then raise exception 'Timeout too early.'; end if;
 if not p_timed_out and now()>=present+interval '50 seconds' then raise exception 'Question time expired.'; end if;
 if exists(select 1 from public.arena_answers where session_id=p_session_id and user_id=u and question_index=idx) then raise exception 'Already answered this round.'; end if;
 select correct_option into correct from public.arena_questions where id=p_question_id and is_active;
 if not found then raise exception 'Question unavailable.'; end if;
 isright:=not p_timed_out and p_answer=correct;
 insert into public.arena_answers(session_id,user_id,question_id,question_index,answer,is_correct,timed_out,presented_at)
 values(p_session_id,u,p_question_id,idx,case when p_timed_out then null else p_answer end,isright,p_timed_out,present);
 update public.arena_session_participants set score=score+case when isright then 1 else 0 end,
   answered_count=answered_count+1,current_index=idx+1,last_seen_at=now()
 where session_id=p_session_id and user_id=u returning score into score_now;
 select count(*) into done from public.arena_answers where session_id=p_session_id and question_index=idx;
 if done=2 then
   update public.arena_sessions set shared_round_index=idx+1,
     shared_round_presented_at=case when idx+1<s.question_count then now() else null end
    where id=p_session_id;
   if idx+1=s.question_count then
     perform public.arena_settle_friend_match(p_session_id);
   end if;
 end if;
 return jsonb_build_object('index',idx,'correct',isright,'score',score_now,'round_complete',done=2,
   'next_index',case when done=2 then idx+1 else idx end);
end $$;

-- Daily reward accounting. Called from the final daily completion transaction.
create or replace function public.arena_award_daily_reward(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); a public.arena_daily_attempts%rowtype; st text; day date; earned numeric(14,2); player numeric(14,2); national numeric(14,2); statepool numeric(14,2);
begin
 if u is null then raise exception 'Sign in first.'; end if;
 select * into a from public.arena_daily_attempts where session_id=p_session_id and user_id=u for update;
 if not found or a.status<>'completed' then raise exception 'Completed Daily Challenge not found.'; end if;
 if exists(select 1 from public.arena_reward_pool_contributions where session_id=p_session_id) then
   return jsonb_build_object('awarded',true,'already_awarded',true);
 end if;
 select p.state into st from public.profiles p where p.id=u and p.locality_verified=true;
 if st is null then raise exception 'Verified state is required.'; end if;
 day:=a.day_key; earned:=a.score::numeric(14,2);
 player:=round(earned/2,2); national:=round(earned/4,2); statepool:=earned-player-national;
 insert into public.community_points_ledger(user_id,points,event_type,idempotency_key,details)
 values(u,player,'arena_daily_award','arena-daily-award:'||p_session_id::text,
   jsonb_build_object('session_id',p_session_id,'correct_answers',a.score,'gross_points',earned));
 insert into public.arena_reward_pool_contributions(user_id,day_key,state_name,national_amount,state_amount,correct_answers,session_id)
 values(u,day,st,national,statepool,a.score,p_session_id);
 insert into public.arena_reward_pools(pool_year,pool_scope,state_name,amount)
 values(extract(year from day)::integer,'national','',national),
       (extract(year from day)::integer,'state',st,statepool)
 on conflict(pool_year,pool_scope,state_name) do update set amount=arena_reward_pools.amount+excluded.amount
 where arena_reward_pools.status='open';
 return jsonb_build_object('awarded',true,'player_points',player,'national_pool',national,'state_pool',statepool);
end $$;

-- Settlement: ranking comes from completed Daily Challenge only. Deterministic
-- ranking by annual score, then cumulative elapsed time, then user id. Exact cents
-- are allocated using largest-remainder cent distribution so payouts sum exactly.
create or replace function public.arena_settle_annual_pools(p_year integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare scope_row record; pool numeric(14,2); base_cents bigint; rem_cents bigint; paid numeric(14,2); n integer; r record; pct numeric; cents bigint; totalpaid numeric(14,2):=0;
begin
 if not public.is_admin() then raise exception 'Administrator access required.'; end if;
 for scope_row in select * from public.arena_reward_pools where pool_year=p_year and status='open' order by pool_scope,state_name for update loop
   select amount into pool from public.arena_reward_pools where pool_year=p_year and pool_scope=scope_row.pool_scope and state_name=scope_row.state_name;
   for r in
     with ranked as (
       select a.user_id,sum(a.score)::integer as score,sum(coalesce(a.elapsed_seconds,0))::bigint as elapsed,
         row_number() over(order by sum(a.score) desc,sum(coalesce(a.elapsed_seconds,0)) asc,a.user_id) as rn
       from public.arena_daily_attempts a
       where a.status='completed' and extract(year from a.day_key)=p_year
         and (scope_row.pool_scope='national' or exists(select 1 from public.arena_daily_attempts x
              where x.user_id=a.user_id and x.day_key=a.day_key and x.status='completed'
                and exists(select 1 from public.profiles p where p.id=x.user_id and p.state=scope_row.state_name)))
       group by a.user_id
     ) select * from ranked where rn<=25 order by rn
   loop
     pct:=case when r.rn=1 then 0.10 when r.rn=2 then 0.08 when r.rn=3 then 0.06 else 0.76/22 end;
     cents:=floor(pool*100*pct);
     insert into public.arena_annual_payouts(pool_year,pool_scope,state_name,user_id,rank,percentage,amount)
     values(p_year,scope_row.pool_scope,scope_row.state_name,r.user_id,r.rn,pct,cents/100.0)
     on conflict do nothing;
   end loop;
   select coalesce(sum(amount),0) into paid from public.arena_annual_payouts
    where pool_year=p_year and pool_scope=scope_row.pool_scope and state_name=scope_row.state_name;
   update public.arena_reward_pools set distributed_amount=paid,status='settled',settled_at=now()
    where pool_year=p_year and pool_scope=scope_row.pool_scope and state_name=scope_row.state_name;
   totalpaid:=totalpaid+paid;
 end loop;
 return jsonb_build_object('year',p_year,'paid',totalpaid);
end $$;

revoke all on function public.arena_friend_hold_stake(uuid) from public,anon;
revoke all on function public.arena_friend_round_state(uuid) from public,anon;
revoke all on function public.arena_friend_submit_answer(uuid,uuid,text,boolean) from public,anon;
revoke all on function public.arena_award_daily_reward(uuid) from public,anon;
revoke all on function public.arena_settle_annual_pools(integer) from public,anon,authenticated;
grant execute on function public.arena_friend_hold_stake(uuid) to authenticated;
grant execute on function public.arena_friend_round_state(uuid) to authenticated;
grant execute on function public.arena_friend_submit_answer(uuid,uuid,text,boolean) to authenticated;
grant execute on function public.arena_award_daily_reward(uuid) to authenticated;
grant execute on function public.arena_settle_annual_pools(integer) to service_role;


-- 2a. Keep the profile summary contract and expose the Arena-earned breakdown.
create or replace function public.get_my_reward_summary()
returns jsonb language plpgsql stable security definer set search_path='public' as $$
declare
 u uuid:=auth.uid(); verified boolean; earned numeric(14,2); transfers numeric(14,2);
 balance numeric(14,2); qualifying numeric(14,2); arena_earned numeric(14,2);
 pubid text; badge_name text; recent_rows jsonb;
begin
 if u is null then raise exception 'Sign in to view your rewards.'; end if;
 select locality_verified,public_id into verified,pubid from public.profiles where id=u;
 select coalesce(sum(points) filter(where event_type not in ('points_transfer_in','points_transfer_out')),0),
        coalesce(sum(points) filter(where event_type='points_transfer_in'),0),
        coalesce(sum(points),0),
        coalesce(sum(points) filter(where event_type in
          ('arena_daily_award','arena_friend_stake_out','arena_friend_stake_return','arena_friend_win','arena_friend_loss','arena_annual_payout')),0)
 into earned,transfers,balance,arena_earned
 from public.community_points_ledger where user_id=u;
 qualifying:=public.fixit_user_qualifying_points_decimal(u);
 select badge into badge_name from public.community_badge_public where user_id=u;
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'points',points,'event_type',event_type,
       'created_at',created_at,'details',details) order by created_at desc),'[]'::jsonb)
 into recent_rows from (select * from public.community_points_ledger where user_id=u
                         order by created_at desc limit 12) q;
 return jsonb_build_object(
   'earned_points',earned,'qualifying_points',qualifying,
   'unlocked_qualifying_points',case when coalesce(verified,false) then qualifying else 0 end,
   'locked_qualifying_points',case when coalesce(verified,false) then 0 else qualifying end,
   'locality_verified',coalesce(verified,false),'token_conversion_eligible',coalesce(verified,false),
   'transferred_points',transfers,'points_balance',balance,'arena_points_earned',arena_earned,
   'badge',coalesce(badge_name,'New Contributor'),'public_id',pubid,'recent',recent_rows);
end $$;

-- 2b. Daily awards are posted atomically when a Daily Challenge is completed.
create or replace function public.arena_daily_reward_on_completion()
returns trigger language plpgsql security definer set search_path='' as $$
declare st text; gross numeric(14,2); player numeric(14,2); national numeric(14,2); statepart numeric(14,2);
begin
 if new.status<>'completed' or old.status='completed' then return new; end if;
 select p.state into st from public.profiles p where p.id=new.user_id and p.locality_verified=true;
 if st is null then raise exception 'Verified state is required to allocate Arena rewards.'; end if;
 gross:=new.score::numeric(14,2);
 player:=round(gross/2,2); national:=round(gross/4,2); statepart:=gross-player-national;
 insert into public.community_points_ledger(user_id,points,event_type,idempotency_key,details)
 values(new.user_id,player,'arena_daily_award','arena-daily-award:'||new.user_id::text||':'||new.day_key::text,
   jsonb_build_object('session_id',new.session_id,'correct_answers',new.score,'gross_points',gross))
 on conflict(idempotency_key) do nothing;
 insert into public.arena_reward_pool_contributions(user_id,day_key,state_name,national_amount,state_amount,correct_answers,session_id)
 values(new.user_id,new.day_key,st,national,statepart,new.score,new.session_id)
 on conflict(session_id) do nothing;
 insert into public.arena_reward_pools(pool_year,pool_scope,state_name,amount)
 values(extract(year from new.day_key)::integer,'national','',national),
       (extract(year from new.day_key)::integer,'state',st,statepart)
 on conflict(pool_year,pool_scope,state_name) do update
   set amount=arena_reward_pools.amount+excluded.amount
   where arena_reward_pools.status='open';
 return new;
end $$;
drop trigger if exists arena_daily_reward_completion_trigger on public.arena_daily_attempts;
create trigger arena_daily_reward_completion_trigger
after update of status on public.arena_daily_attempts
for each row execute function public.arena_daily_reward_on_completion();

-- 2c. Millisecond-resolution friend result settlement. Winner receives both stakes
-- (10.00 total); loser loses their 5.00. An exact score+finish-time draw returns
-- each player's own stake. The unique settlement keys make retries harmless.
create or replace function public.arena_settle_friend_match(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.arena_session_participants%rowtype; b public.arena_session_participants%rowtype;
 ta timestamptz; tb timestamptz; winner uuid; loser uuid; sa numeric(14,2); sb numeric(14,2);
begin
 select * into a from public.arena_session_participants where session_id=p_session_id order by user_id limit 1 for update;
 select * into b from public.arena_session_participants where session_id=p_session_id and user_id<>a.user_id limit 1 for update;
 if a.user_id is null or b.user_id is null then raise exception 'Both players are required.'; end if;
 if a.answered_count<a.current_index or b.answered_count<b.current_index then raise exception 'Invalid match progress.'; end if;
 if a.answered_count<>(select question_count from public.arena_sessions where id=p_session_id)
    or b.answered_count<>(select question_count from public.arena_sessions where id=p_session_id) then
   raise exception 'Both players must finish every question.';
 end if;
 perform pg_advisory_xact_lock(hashtext('arena-friend-settle:'||p_session_id::text));
 if exists(select 1 from public.arena_sessions where id=p_session_id and friend_settled_at is not null) then
   return jsonb_build_object('settled',true,'already_settled',true);
 end if;
 select max(answered_at) into ta from public.arena_answers where session_id=p_session_id and user_id=a.user_id;
 select max(answered_at) into tb from public.arena_answers where session_id=p_session_id and user_id=b.user_id;
 if a.score>b.score then winner:=a.user_id; loser:=b.user_id;
 elsif b.score>a.score then winner:=b.user_id; loser:=a.user_id;
 elsif ta<tb then winner:=a.user_id; loser:=b.user_id;
 elsif tb<ta then winner:=b.user_id; loser:=a.user_id;
 end if;
 if winner is null then
   insert into public.community_points_ledger(user_id,points,event_type,idempotency_key,details)
   values(a.user_id,5,'arena_friend_stake_return','arena-draw-return:'||p_session_id::text||':'||a.user_id::text,jsonb_build_object('session_id',p_session_id)),
         (b.user_id,5,'arena_friend_stake_return','arena-draw-return:'||p_session_id::text||':'||b.user_id::text,jsonb_build_object('session_id',p_session_id))
   on conflict(idempotency_key) do nothing;
   update public.arena_friend_stakes set status='returned',settled_at=now() where session_id=p_session_id;
 else
   insert into public.community_points_ledger(user_id,points,event_type,idempotency_key,details)
   values(winner,10,'arena_friend_win','arena-friend-win:'||p_session_id::text||':'||winner::text,jsonb_build_object('session_id',p_session_id,'opponent',loser))
   on conflict(idempotency_key) do nothing;
   update public.arena_friend_stakes set status=case when user_id=winner then 'won' else 'lost' end,settled_at=now()
    where session_id=p_session_id;
 end if;
 update public.arena_sessions set status='completed',completed_at=now(),friend_settled_at=now() where id=p_session_id;
 return jsonb_build_object('settled',true,'winner_id',winner,'draw',winner is null,
   'player_a_score',a.score,'player_b_score',b.score,'player_a_finish',ta,'player_b_finish',tb);
end $$;

-- Annual payout cents are reconciled to the exact pool amount. The top-three
-- percentages are fixed; ranks 4–25 split the remainder equally. Any cent
-- remainder is assigned in rank order, never lost.
create or replace function public.arena_reconcile_annual_payouts(p_year integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare p record; total numeric(14,2); paid numeric(14,2); rem integer; rowp record; i integer;
begin
 if not public.is_admin() then raise exception 'Administrator access required.'; end if;
 for p in select * from public.arena_reward_pools where pool_year=p_year and status='open' for update loop
   select coalesce(sum(amount),0) into total from public.arena_annual_payouts
    where pool_year=p_year and pool_scope=p.pool_scope and state_name=p.state_name;
   rem:=round((p.amount-total)*100)::integer;
   if rem>0 then
     for rowp in select user_id,rank from public.arena_annual_payouts
       where pool_year=p_year and pool_scope=p.pool_scope and state_name=p.state_name order by rank loop
       exit when rem<=0;
       update public.arena_annual_payouts set amount=amount+0.01
        where pool_year=p_year and pool_scope=p.pool_scope and state_name=p.state_name and user_id=rowp.user_id;
       rem:=rem-1;
     end loop;
   end if;
   select coalesce(sum(amount),0) into paid from public.arena_annual_payouts
    where pool_year=p_year and pool_scope=p.pool_scope and state_name=p.state_name;
   update public.arena_reward_pools set distributed_amount=paid,status='settled',settled_at=now()
    where pool_year=p_year and pool_scope=p.pool_scope and state_name=p.state_name;
 end loop;
 return jsonb_build_object('year',p_year,'reconciled',true);
end $$;

revoke all on function public.arena_daily_reward_on_completion() from public,anon,authenticated;
revoke all on function public.arena_settle_friend_match(uuid) from public,anon;
revoke all on function public.arena_reconcile_annual_payouts(integer) from public,anon,authenticated;
grant execute on function public.arena_settle_friend_match(uuid) to authenticated;
grant execute on function public.arena_reconcile_annual_payouts(integer) to service_role;


-- Badge progression uses decimal qualifying points while preserving the existing
-- bigint civic helper and the permanent-earned-badge rules.
create or replace function public.fixit_award_qualifying_badges(p_user_id uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v_verified boolean; v_points numeric(14,2); v_first_places bigint; v_tier record;
begin
 if p_user_id is null then return; end if;
 select locality_verified into v_verified from public.profiles where id=p_user_id;
 if not found or not coalesce(v_verified,false) then return; end if;
 v_points:=public.fixit_user_qualifying_points_decimal(p_user_id);
 for v_tier in
  select * from (values
   ('Beginner'::text,1::smallint,1::bigint),
   ('Contributor'::text,2::smallint,1000::bigint),
   ('Community Advocate'::text,3::smallint,10000::bigint),
   ('Change Maker'::text,4::smallint,100000::bigint),
   ('Community Champion'::text,5::smallint,1000000::bigint),
   ('Ruby'::text,6::smallint,10000000::bigint)
  ) as tiers(badge,tier,threshold)
  where v_points>=threshold order by tier
 loop
  insert into public.community_badges_earned(user_id,badge,tier,points_threshold,
    qualifying_points_at_award,award_source,award_evidence)
  values(p_user_id,v_tier.badge,v_tier.tier,v_tier.threshold,v_points,
    'qualifying_points',jsonb_build_object('qualifying_points_at_award',v_points))
  on conflict(user_id,badge) do nothing;
 end loop;
 select count(*)::bigint into v_first_places
 from public.community_badge_state_first_place_history where user_id=p_user_id;
 if v_points>=10000000 and v_first_places>=30 then
  insert into public.community_badges_earned(user_id,badge,tier,points_threshold,
    qualifying_points_at_award,award_source,award_evidence)
  values(p_user_id,'Diamond',7,10000000,v_points,'state_leaderboard',
   jsonb_build_object('qualifying_points_at_award',v_points,
    'state_wide_first_place_appearances',v_first_places))
  on conflict(user_id,badge) do nothing;
 end if;
end $$;
revoke all on function public.fixit_award_qualifying_badges(uuid) from public,anon,authenticated,service_role;


commit;
