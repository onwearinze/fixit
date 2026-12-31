-- FixIt Arena hardening and annual question rotation.
-- Additive Arena-only migration. Does not alter FixIt registration or civic tables.
-- Locality verification is enforced only by Arena RPCs; normal FixIt registration remains unchanged.

-- 1. Correct least-privilege access: clients may read question display fields only.
revoke all on table public.arena_questions from anon, authenticated;
grant select(id, category, subcategory, question_text, options, difficulty)
  on table public.arena_questions to authenticated;

-- 2. One annual question-use record per question, with same-day cross-track sharing.
create table if not exists public.arena_daily_question_usage (
  question_id uuid not null references public.arena_questions(id) on delete restrict,
  year_key integer not null,
  day_key date not null,
  first_track text not null check (first_track in ('art','science','hybrid')),
  created_at timestamptz not null default now(),
  primary key(question_id, year_key)
);
create index if not exists arena_daily_question_usage_day_idx
  on public.arena_daily_question_usage(day_key, question_id);

alter table public.arena_daily_question_usage enable row level security;
revoke all on table public.arena_daily_question_usage from anon, authenticated;

-- 3. Distinct daily attempt ledger, including missed zero-score days.
create table if not exists public.arena_daily_attempts (
  user_id uuid not null references auth.users(id) on delete cascade,
  day_key date not null,
  track text not null check (track in ('art','science','hybrid')),
  status text not null check (status in ('started','completed','missed')),
  session_id uuid references public.arena_sessions(id) on delete set null,
  score integer not null default 0 check (score >= 0),
  question_count integer not null default 15 check (question_count = 15),
  elapsed_seconds integer,
  started_at timestamptz,
  completed_at timestamptz,
  missed_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key(user_id, day_key),
  constraint arena_daily_attempt_state_check check (
    (status='started' and started_at is not null and completed_at is null and missed_at is null)
    or (status='completed' and started_at is not null and completed_at is not null and missed_at is null)
    or (status='missed' and score=0 and completed_at is null and missed_at is not null)
  )
);
create index if not exists arena_daily_attempts_day_idx
  on public.arena_daily_attempts(day_key, status, track);
alter table public.arena_daily_attempts enable row level security;
drop policy if exists "Arena users read own daily attempts" on public.arena_daily_attempts;
create policy "Arena users read own daily attempts"
  on public.arena_daily_attempts for select to authenticated
  using (user_id = (select auth.uid()));
revoke all on table public.arena_daily_attempts from anon, authenticated;
grant select on table public.arena_daily_attempts to authenticated;

-- 4. Durable weekly/monthly/yearly aggregates and personal bests.
create table if not exists public.arena_period_scores (
  user_id uuid not null references auth.users(id) on delete cascade,
  period_type text not null check (period_type in ('week','month','year')),
  period_start date not null,
  period_end date not null,
  total_score integer not null default 0,
  completed_days integer not null default 0,
  updated_at timestamptz not null default now(),
  primary key(user_id, period_type, period_start)
);
create table if not exists public.arena_personal_records (
  user_id uuid not null references auth.users(id) on delete cascade,
  record_type text not null check (record_type in ('daily','weekly','monthly','yearly')),
  best_score integer not null default 0,
  period_start date not null,
  period_end date not null,
  achieved_at timestamptz not null default now(),
  primary key(user_id, record_type)
);
alter table public.arena_period_scores enable row level security;
alter table public.arena_personal_records enable row level security;
drop policy if exists "Arena users read own period scores" on public.arena_period_scores;
create policy "Arena users read own period scores" on public.arena_period_scores
  for select to authenticated using (user_id=(select auth.uid()));
drop policy if exists "Arena users read own personal records" on public.arena_personal_records;
create policy "Arena users read own personal records" on public.arena_personal_records
  for select to authenticated using (user_id=(select auth.uid()));
revoke all on table public.arena_period_scores, public.arena_personal_records from anon, authenticated;
grant select on table public.arena_period_scores, public.arena_personal_records to authenticated;

-- 5. Idempotent missed-attempt synchronisation. Call when Arena opens and before daily start.
-- Uses WAT date/time. A participant who started already is never marked missed.
create or replace function public.arena_sync_daily_miss()
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_uid uuid := auth.uid();
  v_day date := (now() at time zone 'Africa/Lagos')::date;
  v_track text;
  v_inserted integer := 0;
begin
  if v_uid is null then raise exception 'Sign in first.'; end if;
  if (now() at time zone 'Africa/Lagos')::time < time '21:00' then
    return jsonb_build_object('recorded',false,'reason','window_still_open');
  end if;
  select m.track into v_track
    from public.arena_members m
    join public.profiles p on p.id=m.user_id
   where m.user_id=v_uid and m.is_active and p.locality_verified=true;
  if v_track is null then return jsonb_build_object('recorded',false,'reason','not_eligible'); end if;

  insert into public.arena_daily_attempts(user_id,day_key,track,status,score,missed_at)
  values(v_uid,v_day,v_track,'missed',0,now())
  on conflict(user_id,day_key) do nothing;
  get diagnostics v_inserted = row_count;
  return jsonb_build_object('recorded',v_inserted=1,'day_key',v_day);
end $$;

-- 6. Rebuild a session's active state after reload. A current question whose 50s
-- deadline elapsed is atomically recorded as timed out, then the caller resumes
-- at the next question. A completed session returns a result-only payload.
create or replace function public.arena_resume_active_session()
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_uid uuid := auth.uid();
  v_s public.arena_sessions%rowtype;
  v_p public.arena_session_participants%rowtype;
  v_qid uuid;
  v_correct text;
  v_elapsed numeric;
  v_remaining integer;
  v_total integer;
begin
  if v_uid is null then raise exception 'Sign in first.'; end if;

  select s.* into v_s
    from public.arena_sessions s
    join public.arena_session_participants p on p.session_id=s.id
   where p.user_id=v_uid
     and s.status in ('waiting','in_progress','completed','forfeited')
   order by coalesce(s.started_at,s.created_at) desc
   limit 1;

  if not found then return jsonb_build_object('found',false); end if;

  select * into v_p from public.arena_session_participants
   where session_id=v_s.id and user_id=v_uid for update;
  if not found then return jsonb_build_object('found',false); end if;

  if v_s.status in ('completed','forfeited','expired') or v_p.forfeited then
    return jsonb_build_object(
      'found',true,'status',v_s.status,'session_id',v_s.id,
      'session_type',v_s.session_type,'track',v_s.track,
      'question_count',v_s.question_count,'current_index',v_p.current_index,
      'score',v_p.score,'result_only',true
    );
  end if;

  if v_s.status='waiting' then
    return jsonb_build_object(
      'found',true,'status','waiting','session_id',v_s.id,
      'session_type',v_s.session_type,'track',v_s.track,
      'question_count',v_s.question_count,'current_index',v_p.current_index,
      'result_only',false
    );
  end if;

  if v_p.current_index >= v_s.question_count then
    return jsonb_build_object(
      'found',true,'status','in_progress','session_id',v_s.id,
      'session_type',v_s.session_type,'track',v_s.track,
      'question_count',v_s.question_count,'current_index',v_p.current_index,
      'score',v_p.score,'result_only',true
    );
  end if;

  v_qid := v_s.question_ids[v_p.current_index+1];
  if v_p.question_presented_at is not null then
    v_elapsed := extract(epoch from (now()-v_p.question_presented_at));
    if v_elapsed >= 50 then
      select correct_option into v_correct from public.arena_questions where id=v_qid;
      insert into public.arena_answers(session_id,user_id,question_id,question_index,answer,is_correct,timed_out,presented_at)
      values(v_s.id,v_uid,v_qid,v_p.current_index,null,false,true,v_p.question_presented_at)
      on conflict(session_id,user_id,question_index) do nothing;
      update public.arena_session_participants
         set current_index=current_index+1,
             answered_count=answered_count+1,
             question_presented_at=null,
             last_seen_at=now()
       where session_id=v_s.id and user_id=v_uid
         and current_index=v_p.current_index;
      v_p.current_index := v_p.current_index+1;
      v_p.question_presented_at := null;
      if v_p.current_index >= v_s.question_count then
        return jsonb_build_object(
          'found',true,'status','in_progress','session_id',v_s.id,
          'session_type',v_s.session_type,'track',v_s.track,
          'question_count',v_s.question_count,'current_index',v_p.current_index,
          'score',v_p.score,'result_only',true
        );
      end if;
      v_qid := v_s.question_ids[v_p.current_index+1];
    else
      v_remaining := greatest(1,ceil(50-v_elapsed)::integer);
    end if;
  else
    v_remaining := 50;
  end if;

  return jsonb_build_object(
    'found',true,'status',v_s.status,'session_id',v_s.id,
    'session_type',v_s.session_type,'track',v_s.track,
    'question_count',v_s.question_count,'current_index',v_p.current_index,
    'question_id',v_qid,'remaining_seconds',coalesce(v_remaining,50),
    'result_only',false
  );
end $$;

-- 7. Start daily now creates a distinct attempt row. Question-set annual allocation
-- is handled by the reservation RPC below; this replaces the old unsafe random allocator.
create or replace function public.arena_reserve_daily_set(p_track text, p_day date, p_uid uuid)
returns uuid[] language plpgsql security definer set search_path='' as $$
declare
  v_ids uuid[];
  v_shared uuid[];
  v_art uuid[];
  v_science uuid[];
  v_history uuid[];
  v_current uuid[];
  v_year integer := extract(year from p_day)::integer;
  v_need integer;
begin
  if p_track not in ('art','science','hybrid') then raise exception 'Invalid Arena track.'; end if;
  perform pg_advisory_xact_lock(hashtext('fixit-arena-daily-rotation-'||v_year::text));

  select question_ids into v_ids from public.arena_daily_question_sets
   where day_key=p_day and track=p_track;
  if v_ids is not null then return v_ids; end if;

  -- Existing same-day History/Current Affairs allocations are shared by every track.
  select array_agg(question_id order by question_id) into v_history
    from public.arena_daily_question_usage u join public.arena_questions q on q.id=u.question_id
   where u.day_key=p_day and q.category='history';
  select array_agg(question_id order by question_id) into v_current
    from public.arena_daily_question_usage u join public.arena_questions q on q.id=u.question_id
   where u.day_key=p_day and q.category='current_affairs';

  -- Art and Science tracks each require 5 History + 5 Current Affairs.
  -- Hybrid requires five shared questions drawn from the same shared categories.
  if p_track in ('art','science') then
    if coalesce(cardinality(v_history),0)<5 then
      select coalesce(v_history,'{}') || array_agg(id order by random())
        into v_history from (
          select id from public.arena_questions q
           where q.is_active and q.category='history'
             and not exists(select 1 from public.arena_daily_question_usage u where u.question_id=q.id and u.year_key=v_year)
             and not (q.id=any(coalesce(v_history,'{}'::uuid[])))
           order by random() limit 5-cardinality(coalesce(v_history,'{}'::uuid[]))
        ) x;
    end if;
    if coalesce(cardinality(v_current),0)<5 then
      select coalesce(v_current,'{}') || array_agg(id order by random())
        into v_current from (
          select id from public.arena_questions q
           where q.is_active and q.category='current_affairs'
             and not exists(select 1 from public.arena_daily_question_usage u where u.question_id=q.id and u.year_key=v_year)
             and not (q.id=any(coalesce(v_current,'{}'::uuid[])))
           order by random() limit 5-cardinality(coalesce(v_current,'{}'::uuid[]))
        ) x;
    end if;
  else
    -- Hybrid's shared five are drawn from both shared categories; prefer same-day allocations.
    select coalesce(v_history,'{}') || coalesce(v_current,'{}') into v_shared;
    if cardinality(coalesce(v_shared,'{}'::uuid[]))<5 then
      select coalesce(v_shared,'{}') || array_agg(id order by random())
        into v_shared from (
          select id from public.arena_questions q
           where q.is_active and q.category in ('history','current_affairs')
             and not exists(select 1 from public.arena_daily_question_usage u where u.question_id=q.id and u.year_key=v_year)
             and not (q.id=any(coalesce(v_shared,'{}'::uuid[])))
           order by random() limit 5-cardinality(coalesce(v_shared,'{}'::uuid[]))
        ) x;
    end if;
  end if;

  if p_track='art' then
    select array_agg(id order by random()) into v_art from (
      select id from public.arena_questions q where q.is_active and q.category='art'
       and not exists(select 1 from public.arena_daily_question_usage u where u.question_id=q.id and u.year_key=v_year)
       order by random() limit 5) x;
    v_ids:=coalesce(v_art,'{}')||coalesce(v_history[1:5],'{}')||coalesce(v_current[1:5],'{}');
  elsif p_track='science' then
    select array_agg(id order by random()) into v_science from (
      select id from public.arena_questions q where q.is_active and q.category='science'
       and not exists(select 1 from public.arena_daily_question_usage u where u.question_id=q.id and u.year_key=v_year)
       order by random() limit 5) x;
    v_ids:=coalesce(v_science,'{}')||coalesce(v_history[1:5],'{}')||coalesce(v_current[1:5],'{}');
  else
    select array_agg(id order by random()) into v_art from (
      select id from public.arena_questions q where q.is_active and q.category='art'
       and not exists(select 1 from public.arena_daily_question_usage u where u.question_id=q.id and u.year_key=v_year)
       order by random() limit 5) x;
    select array_agg(id order by random()) into v_science from (
      select id from public.arena_questions q where q.is_active and q.category='science'
       and not exists(select 1 from public.arena_daily_question_usage u where u.question_id=q.id and u.year_key=v_year)
       order by random() limit 5) x;
    v_ids:=coalesce(v_art,'{}')||coalesce(v_science,'{}')||coalesce(v_shared[1:5],'{}');
  end if;

  if cardinality(coalesce(v_ids,'{}'::uuid[]))<>15 then
    raise exception 'Insufficient unused annual questions for this track. Add more approved questions; questions will not be repeated.';
  end if;

  insert into public.arena_daily_question_usage(question_id,year_key,day_key,first_track)
  select distinct id,v_year,p_day,p_track from unnest(v_ids) id
  on conflict(question_id,year_key) do nothing;

  -- Verify no cross-track race or accidental reuse was silently accepted.
  if exists (
    select 1 from unnest(v_ids) id
    where not exists(select 1 from public.arena_daily_question_usage u
      where u.question_id=id and u.year_key=v_year and u.day_key=p_day)
  ) then raise exception 'Annual question reservation conflict. Please retry.'; end if;

  insert into public.arena_daily_question_sets(day_key,track,question_ids,created_by)
  values(p_day,p_track,v_ids,p_uid)
  on conflict(day_key,track) do nothing;
  select question_ids into v_ids from public.arena_daily_question_sets
   where day_key=p_day and track=p_track;
  return v_ids;
end $$;

-- Replace daily start to use the coordinated annual allocator.
create or replace function public.arena_start_daily()
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_uid uuid:=auth.uid(); v_track text; v_state text; v_day date;
  v_ids uuid[]; v_shuffled uuid[]; v_session uuid;
begin
  if v_uid is null then raise exception 'Sign in first.'; end if;
  if (now() at time zone 'Africa/Lagos')::time < time '18:00'
     or (now() at time zone 'Africa/Lagos')::time >= time '21:00' then
    raise exception 'Daily Challenge is open from 6:00 PM to 9:00 PM WAT.';
  end if;
  v_day := (now() at time zone 'Africa/Lagos')::date;
  select m.track,p.state into v_track,v_state
    from public.arena_members m join public.profiles p on p.id=m.user_id
   where m.user_id=v_uid and m.is_active and p.locality_verified=true;
  if v_track is null then raise exception 'Verify your locality and join FixIt Arena before participating.'; end if;

  perform pg_advisory_xact_lock(hashtext('fixit-arena-user-day-'||v_uid::text||'-'||v_day::text));
  if exists(select 1 from public.arena_daily_attempts where user_id=v_uid and day_key=v_day) then
    raise exception 'You have already used today’s Daily Challenge attempt.';
  end if;
  v_ids:=public.arena_reserve_daily_set(v_track,v_day,v_uid);
  select array_agg(id order by random()) into v_shuffled from unnest(v_ids) id;

  insert into public.arena_sessions(owner_id,session_type,status,track,question_count,question_ids,current_index,started_at,day_key,state)
  values(v_uid,'daily','in_progress',v_track,15,v_shuffled,0,now(),v_day,v_state)
  returning id into v_session;
  insert into public.arena_session_participants(session_id,user_id,track,display_name,state,ready_at,last_seen_at)
  select v_session,v_uid,v_track,p.display_name,p.state,now(),now() from public.profiles p where p.id=v_uid;
  insert into public.arena_daily_attempts(user_id,day_key,track,status,session_id,score,started_at)
  values(v_uid,v_day,v_track,'started',v_session,0,now());
  return jsonb_build_object(
    'session',jsonb_build_object('id',v_session,'status','in_progress','track',v_track,
      'question_count',15,'current_index',0,'started_at',now()),
    'question_ids',v_shuffled
  );
end $$;

-- Friend challenge pool is restricted to questions already allocated to a Daily Challenge.
-- Track compatibility remains: a Hybrid player adopts the non-Hybrid opponent's track.
create or replace function public.arena_friend_start(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_uid uuid:=auth.uid(); v_s public.arena_sessions%rowtype;
  v_a public.arena_session_participants%rowtype; v_b public.arena_session_participants%rowtype;
  v_pool_track text; v_ids uuid[];
begin
  if v_uid is null then raise exception 'Sign in first.'; end if;
  select * into v_s from public.arena_sessions where id=p_session_id and session_type='friend' for update;
  if not found or v_s.status<>'waiting' then raise exception 'Friend challenge is not waiting.'; end if;
  select * into v_a from public.arena_session_participants where session_id=p_session_id order by ready_at nulls first limit 1 for update;
  select * into v_b from public.arena_session_participants where session_id=p_session_id and user_id<>v_a.user_id limit 1 for update;
  if v_a.user_id<>v_uid or v_a.ready_at is null or v_b.user_id is null or v_b.ready_at is null then
    raise exception 'Both players must be ready before the match starts.';
  end if;
  if v_a.track='hybrid' and v_b.track<>'hybrid' then v_pool_track:=v_b.track;
  elsif v_b.track='hybrid' and v_a.track<>'hybrid' then v_pool_track:=v_a.track;
  else v_pool_track:=v_a.track; end if;

  if v_pool_track='art' then
    select array_agg(question_id order by random()) into v_ids from public.arena_daily_question_usage u
      join public.arena_questions q on q.id=u.question_id
     where q.is_active and q.category in ('art','history','current_affairs');
  elsif v_pool_track='science' then
    select array_agg(question_id order by random()) into v_ids from public.arena_daily_question_usage u
      join public.arena_questions q on q.id=u.question_id
     where q.is_active and q.category in ('science','history','current_affairs');
  else
    select array_agg(question_id order by random()) into v_ids from public.arena_daily_question_usage u
      join public.arena_questions q on q.id=u.question_id where q.is_active;
  end if;
  if cardinality(coalesce(v_ids,'{}'::uuid[]))<v_s.question_count then
    raise exception 'Not enough questions have passed through Daily Challenge for this friend match length.';
  end if;
  select array_agg(id order by random()) into v_ids
    from (select unnest(v_ids) id limit v_s.question_count) chosen;

  update public.arena_sessions set question_ids=v_ids,status='in_progress',started_at=now()
   where id=p_session_id and status='waiting';
  update public.arena_session_participants set current_index=0,question_presented_at=null,last_seen_at=now()
   where session_id=p_session_id;
  return jsonb_build_object(
    'session',jsonb_build_object('id',p_session_id,'status','in_progress','track',v_pool_track,
      'question_count',v_s.question_count,'current_index',0,'started_at',now()),
    'question_ids',v_ids
  );
end $$;

-- Record completion and update durable WAT period totals/personal bests.
create or replace function public.arena_finish_session(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_uid uuid:=auth.uid(); v_score integer; v_answered integer; v_total integer;
  v_type text; v_day date; v_week date; v_month date; v_year date;
  v_elapsed integer; v_period record;
begin
  if v_uid is null then raise exception 'Sign in first.'; end if;
  select p.score,p.answered_count,s.question_count,s.session_type,s.day_key
    into v_score,v_answered,v_total,v_type,v_day
    from public.arena_session_participants p join public.arena_sessions s on s.id=p.session_id
   where p.session_id=p_session_id and p.user_id=v_uid and not p.forfeited
   for update of p;
  if not found then raise exception 'Session not found.'; end if;
  if v_answered<v_total then raise exception 'Answer every question before finishing.'; end if;

  if v_type='daily' then
    update public.arena_sessions set status='completed',completed_at=now()
     where id=p_session_id and status='in_progress';
    v_day:=coalesce(v_day,(now() at time zone 'Africa/Lagos')::date);
    select greatest(0,extract(epoch from (now()-started_at))::integer) into v_elapsed
      from public.arena_sessions where id=p_session_id;
    update public.arena_daily_attempts set status='completed',score=v_score,
      elapsed_seconds=v_elapsed,completed_at=now(),updated_at=now()
     where user_id=v_uid and day_key=v_day and session_id=p_session_id;

    v_week:=date_trunc('week',v_day::timestamp)::date;
    v_month:=date_trunc('month',v_day::timestamp)::date;
    v_year:=make_date(extract(year from v_day)::integer,1,1);

    for v_period in
      select 'week'::text as kind,v_week as pstart,(v_week+6) as pend
      union all select 'month',v_month,(v_month+interval '1 month - 1 day')::date
      union all select 'year',v_year,make_date(extract(year from v_day)::integer,12,31)
    loop
      insert into public.arena_period_scores(user_id,period_type,period_start,period_end,total_score,completed_days)
      select v_uid,v_period.kind,v_period.pstart,v_period.pend,
        coalesce(sum(score),0),count(*) filter(where status='completed')
        from public.arena_daily_attempts
       where user_id=v_uid and day_key between v_period.pstart and v_period.pend
      on conflict(user_id,period_type,period_start) do update
        set total_score=excluded.total_score,completed_days=excluded.completed_days,updated_at=now();

      insert into public.arena_personal_records(user_id,record_type,best_score,period_start,period_end,achieved_at)
      select v_uid,case v_period.kind when 'week' then 'weekly' when 'month' then 'monthly' else 'yearly' end,
        coalesce(sum(score),0),v_period.pstart,v_period.pend,now()
        from public.arena_daily_attempts
       where user_id=v_uid and day_key between v_period.pstart and v_period.pend
      on conflict(user_id,record_type) do update
        set best_score=excluded.best_score,period_start=excluded.period_start,
            period_end=excluded.period_end,achieved_at=excluded.achieved_at
        where excluded.best_score>public.arena_personal_records.best_score;
    end loop;

    insert into public.arena_personal_records(user_id,record_type,best_score,period_start,period_end,achieved_at)
    values(v_uid,'daily',v_score,v_day,v_day,now())
    on conflict(user_id,record_type) do update
      set best_score=excluded.best_score,period_start=excluded.period_start,
          period_end=excluded.period_end,achieved_at=excluded.achieved_at
      where excluded.best_score>public.arena_personal_records.best_score;
  end if;
  return jsonb_build_object('score',v_score,'total',v_total,'status','completed');
end $$;

-- RPC permissions. Never expose these functions to anonymous callers.
revoke all on function public.arena_sync_daily_miss() from public,anon;
revoke all on function public.arena_resume_active_session() from public,anon;
revoke all on function public.arena_reserve_daily_set(text,date,uuid) from public,anon,authenticated;
grant execute on function public.arena_sync_daily_miss() to authenticated;
grant execute on function public.arena_resume_active_session() to authenticated;
revoke all on function public.arena_start_daily() from public,anon;
grant execute on function public.arena_start_daily() to authenticated;
revoke all on function public.arena_friend_start(uuid) from public,anon;
grant execute on function public.arena_friend_start(uuid) to authenticated;
revoke all on function public.arena_finish_session(uuid) from public,anon;
grant execute on function public.arena_finish_session(uuid) to authenticated;
