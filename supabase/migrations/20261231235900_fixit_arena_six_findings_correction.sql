-- FixIt Arena corrective validation migration.
-- Repairs the six issues identified after commit 9703107:
-- 1) shared friend rounds are polled and advanced from the server cursor;
-- 2) daily awards have exactly one writer (the completion trigger);
-- 3) annual payouts credit the shared qualifying-points ledger exactly once;
-- 4) state rankings use only contributions to that state's pool;
-- 5) New Year settlement is scheduled for 23:00 UTC on 31 December (00:00 WAT);
-- 6) duplicate friend stake definition is removed from the effective schema by
--    retaining one hardened implementation.

begin;

-- The existing completion trigger is the sole award writer. This RPC is retained
-- for compatibility but is read-only; clients cannot trigger a second award.
create or replace function public.arena_award_daily_reward(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare u uuid := auth.uid(); a public.arena_daily_attempts%rowtype;
begin
  if u is null then raise exception 'Sign in first.'; end if;
  select * into a
    from public.arena_daily_attempts
   where session_id=p_session_id and user_id=u and status='completed';
  if not found then raise exception 'Completed Daily Challenge not found.'; end if;
  return jsonb_build_object(
    'awarded', exists(select 1 from public.arena_reward_pool_contributions c
                       where c.session_id=p_session_id),
    'source','completion_trigger',
    'session_id',p_session_id
  );
end
$$;

-- A completion transition creates the contribution first. Only the transaction
-- that successfully inserts that unique session contribution may post ledger
-- points and increment the two pools. This prevents duplicate pool accumulation.
create or replace function public.arena_daily_reward_on_completion()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare
  st text;
  gross numeric(14,2);
  player_part numeric(14,2);
  national_part numeric(14,2);
  state_part numeric(14,2);
  inserted_id bigint;
begin
  if new.status <> 'completed' or old.status = 'completed' then
    return new;
  end if;

  select p.state into st
    from public.profiles p
   where p.id=new.user_id and p.locality_verified=true;

  if st is null or btrim(st)='' then
    raise exception 'Verified state is required to allocate Arena rewards.';
  end if;

  gross := new.score::numeric(14,2);
  player_part := round(gross/2,2);
  national_part := round(gross/4,2);
  state_part := gross-player_part-national_part;

  insert into public.arena_reward_pool_contributions(
    user_id,day_key,state_name,national_amount,state_amount,
    correct_answers,session_id
  )
  values(new.user_id,new.day_key,st,national_part,state_part,new.score,new.session_id)
  on conflict(session_id) do nothing
  returning id into inserted_id;

  if inserted_id is null then
    return new;
  end if;

  insert into public.community_points_ledger(
    user_id,points,event_type,idempotency_key,details
  )
  values(
    new.user_id,player_part,'arena_daily_award',
    'arena-daily-award:'||new.session_id::text,
    jsonb_build_object(
      'session_id',new.session_id,
      'day_key',new.day_key,
      'correct_answers',new.score,
      'gross_points',gross,
      'player_share',player_part,
      'national_share',national_part,
      'state_share',state_part
    )
  )
  on conflict(idempotency_key) do nothing;

  insert into public.arena_reward_pools(pool_year,pool_scope,state_name,amount)
  values
    (extract(year from new.day_key)::integer,'national','',national_part),
    (extract(year from new.day_key)::integer,'state',st,state_part)
  on conflict(pool_year,pool_scope,state_name) do update
    set amount=public.arena_reward_pools.amount+excluded.amount
    where public.arena_reward_pools.status='open';

  perform public.fixit_award_qualifying_badges(new.user_id);
  return new;
end
$$;

drop trigger if exists arena_daily_reward_completion_trigger on public.arena_daily_attempts;
create trigger arena_daily_reward_completion_trigger
after update of status on public.arena_daily_attempts
for each row
execute function public.arena_daily_reward_on_completion();

-- Keep one hardened stake implementation. Advisory lock serializes all stake
-- attempts for a user; the session row lock serializes both players' start path.
create or replace function public.arena_friend_hold_stake(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  u uuid := auth.uid();
  bal numeric(14,2);
begin
  if u is null then raise exception 'Sign in first.'; end if;
  perform pg_advisory_xact_lock(hashtext('arena-stake:'||u::text));
  perform 1 from public.arena_sessions
   where id=p_session_id and session_type='friend' and status='waiting'
   for update;
  if not found then raise exception 'Friend challenge is not waiting.'; end if;
  if not exists(
    select 1 from public.arena_session_participants
     where session_id=p_session_id and user_id=u and not forfeited
  ) then
    raise exception 'You are not an active participant.';
  end if;
  if exists(select 1 from public.arena_friend_stakes
             where session_id=p_session_id and user_id=u) then
    return jsonb_build_object('held',true,'already_held',true);
  end if;

  select coalesce(sum(points),0)::numeric(14,2) into bal
    from public.community_points_ledger where user_id=u;
  if bal < 5.00 then
    raise exception 'Insufficient available qualifying points for the 5.00 stake.';
  end if;

  insert into public.community_points_ledger(
    user_id,points,event_type,idempotency_key,details
  )
  values(
    u,-5.00,'arena_friend_stake_out',
    'arena-stake-out:'||p_session_id::text||':'||u::text,
    jsonb_build_object('session_id',p_session_id,'stake',5.00)
  )
  on conflict(idempotency_key) do nothing;

  insert into public.arena_friend_stakes(session_id,user_id,stake,status)
  values(p_session_id,u,5.00,'held');
  return jsonb_build_object('held',true,'stake',5.00);
end
$$;

-- Server-owned shared cursor and deadline. Both players receive the same
-- question id and remaining time; the cursor advances only after two answers.
create or replace function public.arena_friend_round_state(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  u uuid := auth.uid();
  s public.arena_sessions%rowtype;
  idx integer;
  qid uuid;
  presented timestamptz;
begin
  if u is null then raise exception 'Sign in first.'; end if;
  select * into s from public.arena_sessions
   where id=p_session_id and session_type='friend';
  if not found then raise exception 'Match unavailable.'; end if;
  if not exists(select 1 from public.arena_session_participants
                 where session_id=p_session_id and user_id=u) then
    raise exception 'Not a participant.';
  end if;

  -- Initialise the first shared deadline once, under a row lock.
  if s.status='in_progress' and s.shared_round_presented_at is null
     and s.shared_round_index < s.question_count then
    update public.arena_sessions
       set shared_round_presented_at=clock_timestamp()
     where id=p_session_id and shared_round_presented_at is null
     returning * into s;
    if not found then
      select * into s from public.arena_sessions where id=p_session_id;
    end if;
  end if;

  idx := least(s.shared_round_index,s.question_count);
  qid := s.question_ids[idx+1];
  presented := s.shared_round_presented_at;

  return jsonb_build_object(
    'index',idx,
    'question_id',qid,
    'presented_at',presented,
    'remaining_seconds',
      case when presented is null then 0
           else greatest(0,ceil(50-extract(epoch from(clock_timestamp()-presented)))::integer)
      end,
    'status',s.status,
    'question_count',s.question_count,
    'score',(select p.score from public.arena_session_participants p
              where p.session_id=p_session_id and p.user_id=u),
    'opponent_score',(select p.score from public.arena_session_participants p
                       where p.session_id=p_session_id and p.user_id<>u order by p.user_id limit 1)
  );
end
$$;

create or replace function public.arena_friend_submit_answer(
  p_session_id uuid,
  p_question_id uuid,
  p_answer text,
  p_timed_out boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  u uuid := auth.uid();
  s public.arena_sessions%rowtype;
  idx integer;
  presented timestamptz;
  correct text;
  isright boolean;
  done integer;
  score_now integer;
  settled jsonb;
begin
  if u is null then raise exception 'Sign in first.'; end if;

  select * into s from public.arena_sessions
   where id=p_session_id and session_type='friend' and status='in_progress'
   for update;
  if not found then raise exception 'Match is not active.'; end if;

  if not exists(select 1 from public.arena_session_participants
                 where session_id=p_session_id and user_id=u and not forfeited) then
    raise exception 'Not an active participant.';
  end if;

  idx := s.shared_round_index;
  if idx >= s.question_count or s.question_ids[idx+1] is distinct from p_question_id then
    raise exception 'Question mismatch.';
  end if;

  presented := s.shared_round_presented_at;
  if presented is null then raise exception 'Shared question has not started.'; end if;
  if p_timed_out and clock_timestamp() < presented+interval '50 seconds' then
    raise exception 'Timeout too early.';
  end if;
  if not p_timed_out and clock_timestamp() >= presented+interval '50 seconds' then
    raise exception 'Question time expired; submit timeout.';
  end if;

  if exists(select 1 from public.arena_answers
             where session_id=p_session_id and user_id=u and question_index=idx) then
    raise exception 'Already answered this round.';
  end if;

  select correct_option into correct
    from public.arena_questions where id=p_question_id and is_active;
  if not found then raise exception 'Question unavailable.'; end if;

  isright := not p_timed_out and p_answer=correct;
  insert into public.arena_answers(
    session_id,user_id,question_id,question_index,answer,is_correct,timed_out,presented_at
  )
  values(
    p_session_id,u,p_question_id,idx,
    case when p_timed_out then null else p_answer end,
    isright,p_timed_out,presented
  );

  update public.arena_session_participants
     set score=score+case when isright then 1 else 0 end,
         answered_count=answered_count+1,
         current_index=idx+1,
         last_seen_at=clock_timestamp()
   where session_id=p_session_id and user_id=u
   returning score into score_now;

  select count(*) into done from public.arena_answers
   where session_id=p_session_id and question_index=idx;

  if done=2 then
    update public.arena_sessions
       set shared_round_index=idx+1,
           shared_round_presented_at=case when idx+1<question_count then clock_timestamp() else null end
     where id=p_session_id;

    if idx+1=s.question_count then
      settled := public.arena_settle_friend_match(p_session_id);
    end if;
  end if;

  return jsonb_build_object(
    'index',idx,'correct',isright,'score',score_now,
    'round_complete',done=2,
    'next_index',case when done=2 then idx+1 else idx end,
    'status',case when idx+1=s.question_count and done=2 then 'completed' else 'in_progress' end,
    'settled',coalesce((settled->>'settled')::boolean,false)
  );
end
$$;

-- Finish time is compared at millisecond precision, as specified. Exact score
-- and millisecond-time ties return both original stakes. Winner receives +10
-- after both players have had -5 debited, for a net gain of five.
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
  select * into a from public.arena_session_participants
   where session_id=p_session_id order by user_id limit 1 for update;
  select * into b from public.arena_session_participants
   where session_id=p_session_id and user_id<>a.user_id limit 1 for update;
  if a.user_id is null or b.user_id is null then raise exception 'Both players are required.'; end if;

  if exists(select 1 from public.arena_sessions
             where id=p_session_id and friend_settled_at is not null) then
    return jsonb_build_object('settled',true,'already_settled',true);
  end if;

  if a.answered_count <> (select question_count from public.arena_sessions where id=p_session_id)
     or b.answered_count <> (select question_count from public.arena_sessions where id=p_session_id) then
    raise exception 'Both players must finish every question.';
  end if;

  select max(answered_at) into ta from public.arena_answers
   where session_id=p_session_id and user_id=a.user_id;
  select max(answered_at) into tb from public.arena_answers
   where session_id=p_session_id and user_id=b.user_id;

  if a.score>b.score then
    winner:=a.user_id; loser:=b.user_id;
  elsif b.score>a.score then
    winner:=b.user_id; loser:=a.user_id;
  elsif date_trunc('milliseconds',ta)<date_trunc('milliseconds',tb) then
    winner:=a.user_id; loser:=b.user_id;
  elsif date_trunc('milliseconds',tb)<date_trunc('milliseconds',ta) then
    winner:=b.user_id; loser:=a.user_id;
  end if;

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
     where session_id=p_session_id;
  else
    insert into public.community_points_ledger(
      user_id,points,event_type,idempotency_key,details
    )
    values(
      winner,10.00,'arena_friend_win',
      'arena-friend-win:'||p_session_id::text||':'||winner::text,
      jsonb_build_object('session_id',p_session_id,'opponent',loser,'own_stake_returned',5.00,'opponent_stake_won',5.00)
    )
    on conflict(idempotency_key) do nothing;

    update public.arena_friend_stakes
       set status=case when user_id=winner then 'won' else 'lost' end,
           settled_at=clock_timestamp()
     where session_id=p_session_id;
  end if;

  update public.arena_sessions
     set status='completed',completed_at=clock_timestamp(),friend_settled_at=clock_timestamp()
   where id=p_session_id and friend_settled_at is null;

  perform public.fixit_award_qualifying_badges(a.user_id);
  perform public.fixit_award_qualifying_badges(b.user_id);

  return jsonb_build_object(
    'settled',true,'winner_id',winner,'draw',winner is null,
    'player_a_score',a.score,'player_b_score',b.score,
    'player_a_finish_ms',date_trunc('milliseconds',ta),
    'player_b_finish_ms',date_trunc('milliseconds',tb)
  );
end
$$;

-- Annual pools are ranked independently. National ranking uses all completed
-- Daily Challenge attempts. State ranking uses only attempts represented by
-- contributions to that exact state pool, preventing cross-state contamination.
-- Payout weights follow 10%, 8%, 6%, then equal shares of the remaining 76%.
-- If fewer than 25 eligible users exist, the configured weights are normalised
-- across the actual eligible winners so the pool is still distributed in full.
create or replace function public.arena_settle_annual_pools(p_year integer)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  pool_row record;
  pool_cents bigint;
  weight_sum numeric;
  remainder_cents bigint;
  paid numeric(14,2);
  payout_row record;
  weight numeric;
  base_cents bigint;
  total_paid numeric(14,2):=0;
begin
  for pool_row in
    select * from public.arena_reward_pools
     where pool_year=p_year and status='open'
     order by pool_scope,state_name
     for update
  loop
    pool_cents := round(pool_row.amount*100)::bigint;

    -- Rank eligible users for this pool. The state branch is contribution-scoped.
    create temporary table if not exists arena_annual_rank_work(
      user_id uuid, rank_no integer, score bigint, elapsed bigint, weight numeric, base_cents bigint
    ) on commit drop;
    truncate table arena_annual_rank_work;

    if pool_row.pool_scope='national' then
      insert into arena_annual_rank_work(user_id,rank_no,score,elapsed)
      select user_id,
             row_number() over(order by score desc,elapsed asc,user_id),
             score,elapsed
      from (
        select a.user_id,sum(a.score)::bigint score,
               sum(coalesce(a.elapsed_seconds,0))::bigint elapsed
        from public.arena_daily_attempts a
        where a.status='completed' and extract(year from a.day_key)=p_year
        group by a.user_id
      ) q
      order by score desc,elapsed asc,user_id
      limit 25;
    else
      insert into arena_annual_rank_work(user_id,rank_no,score,elapsed)
      select user_id,
             row_number() over(order by score desc,elapsed asc,user_id),
             score,elapsed
      from (
        select c.user_id,sum(a.score)::bigint score,
               sum(coalesce(a.elapsed_seconds,0))::bigint elapsed
        from public.arena_reward_pool_contributions c
        join public.arena_daily_attempts a
          on a.session_id=c.session_id and a.user_id=c.user_id
        where c.state_name=pool_row.state_name
          and extract(year from c.day_key)=p_year
          and a.status='completed'
        group by c.user_id
      ) q
      order by score desc,elapsed asc,user_id
      limit 25;
    end if;

    select count(*) into weight_sum from arena_annual_rank_work;
    if weight_sum=0 then
      raise exception 'No eligible winners for % pool % in year %; pool remains open.',
        pool_row.pool_scope,pool_row.state_name,p_year;
    end if;

    -- The specified 76% is shared equally among ranks 4–25. For fewer than
    -- 25 entrants, normalise the available rank weights to distribute all cents.
    update arena_annual_rank_work
       set weight=case rank_no when 1 then 10::numeric when 2 then 8::numeric
                               when 3 then 6::numeric else 76::numeric/22 end;
    select sum(weight) into weight_sum from arena_annual_rank_work;
    update arena_annual_rank_work
       set base_cents=floor(pool_cents*weight/weight_sum)::bigint;

    select pool_cents-coalesce(sum(base_cents),0) into remainder_cents
      from arena_annual_rank_work;

    -- Largest-remainder cents are assigned deterministically by rank.
    with ordered as (
      select user_id,rank_no,
             row_number() over(order by
               (pool_cents*weight/weight_sum-floor(pool_cents*weight/weight_sum)) desc,
               rank_no) as cent_order
      from arena_annual_rank_work
    )
    update arena_annual_rank_work w
       set base_cents=w.base_cents+case when o.cent_order<=remainder_cents then 1 else 0 end
      from ordered o where o.user_id=w.user_id;

    for payout_row in
      select * from arena_annual_rank_work order by rank_no
    loop
      insert into public.arena_annual_payouts(
        pool_year,pool_scope,state_name,user_id,rank,percentage,amount
      )
      values(
        p_year,pool_row.pool_scope,pool_row.state_name,payout_row.user_id,
        payout_row.rank_no,
        payout_row.weight/weight_sum,
        payout_row.base_cents/100.0
      )
      on conflict(pool_year,pool_scope,state_name,user_id) do update
        set rank=excluded.rank,percentage=excluded.percentage,amount=excluded.amount;

      insert into public.community_points_ledger(
        user_id,points,event_type,idempotency_key,details
      )
      values(
        payout_row.user_id,payout_row.base_cents/100.0,'arena_annual_payout',
        'arena-annual-payout:'||p_year::text||':'||pool_row.pool_scope||':'||
          coalesce(nullif(pool_row.state_name,''),'national')||':'||payout_row.user_id::text,
        jsonb_build_object(
          'pool_year',p_year,'pool_scope',pool_row.pool_scope,
          'state',pool_row.state_name,'rank',payout_row.rank_no,
          'percentage',payout_row.weight/weight_sum
        )
      )
      on conflict(idempotency_key) do nothing;
    end loop;

    select coalesce(sum(amount),0)::numeric(14,2) into paid
      from public.arena_annual_payouts
     where pool_year=p_year and pool_scope=pool_row.pool_scope and state_name=pool_row.state_name;

    if paid<>pool_row.amount then
      raise exception 'Annual payout reconciliation failed for %/%: pool %, paid %.',
        pool_row.pool_scope,pool_row.state_name,pool_row.amount,paid;
    end if;

    update public.arena_reward_pools
       set distributed_amount=paid,status='settled',settled_at=clock_timestamp()
     where pool_year=p_year and pool_scope=pool_row.pool_scope and state_name=pool_row.state_name;

    total_paid:=total_paid+paid;
  end loop;

  return jsonb_build_object('year',p_year,'paid',total_paid,'settled',true);
end
$$;

-- Annual settlement runs at 23:00 UTC on 31 December, which is 00:00 WAT
-- on 1 January. The function derives the completed year from Africa/Lagos.
do $$
declare existing_job bigint;
begin
  select jobid into existing_job from cron.job
   where jobname='fixit-arena-annual-settlement';
  if existing_job is not null then
    perform cron.unschedule(existing_job);
  end if;
  perform cron.schedule(
    'fixit-arena-annual-settlement',
    '0 23 31 12 *',
    $job$
      select public.arena_settle_annual_pools(
        extract(year from timezone('Africa/Lagos',clock_timestamp()))::integer-1
      );
    $job$
  );
end
$$;

-- Least-privilege grants. The annual function is callable by cron only.
revoke all on function public.arena_award_daily_reward(uuid) from public,anon;
grant execute on function public.arena_award_daily_reward(uuid) to authenticated;
revoke all on function public.arena_friend_hold_stake(uuid) from public,anon;
grant execute on function public.arena_friend_hold_stake(uuid) to authenticated;
revoke all on function public.arena_friend_round_state(uuid) from public,anon;
grant execute on function public.arena_friend_round_state(uuid) to authenticated;
revoke all on function public.arena_friend_submit_answer(uuid,uuid,text,boolean) from public,anon;
grant execute on function public.arena_friend_submit_answer(uuid,uuid,text,boolean) to authenticated;
revoke all on function public.arena_settle_friend_match(uuid) from public,anon,authenticated;
revoke all on function public.arena_settle_annual_pools(integer) from public,anon,authenticated;

commit;
