-- FixIt Arena Batch 3: daily session expiry and submission deadline.
-- Daily sessions can finish until 21:15 WAT.
-- Remaining questions then become zero-point timed-out answers.

begin;

-- Preserve the existing implementation behind a deadline guard.
alter function public.arena_submit_answer(uuid, uuid, text, boolean)
  rename to arena_submit_answer_before_batch3;

-- Prevent direct calls to the original implementation bypassing the guard.
revoke all on function public.arena_submit_answer_before_batch3(uuid, uuid, text, boolean)
  from public, anon, authenticated;

create or replace function public.arena_submit_answer(
  p_session_id uuid,
  p_question_id uuid,
  p_answer text,
  p_timed_out boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
  v_day date;
begin
  if auth.uid() is null then
    raise exception 'Sign in to answer Arena questions.';
  end if;

  -- Lock the session so submission and expiry cannot pass each other.
  select session_type, day_key
    into v_type, v_day
    from public.arena_sessions
   where id = p_session_id
     and status = 'in_progress'
   for update;

  if not found then
    raise exception 'This session is no longer active.';
  end if;

  if v_type = 'daily'
     and clock_timestamp() >=
         ((v_day + time '21:15') at time zone 'Africa/Lagos') then
    raise exception 'The Daily Challenge completion window has closed.';
  end if;

  return public.arena_submit_answer_before_batch3(
    p_session_id, p_question_id, p_answer, p_timed_out
  );
end;
$$;

revoke all on function public.arena_submit_answer(uuid, uuid, text, boolean)
  from public, anon;

grant execute on function public.arena_submit_answer(uuid, uuid, text, boolean)
  to authenticated;

-- Finalise expired Daily Challenge attempts.
create or replace function public.arena_expire_daily_sessions()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  v_count integer := 0;
  v_previous_sub text;
begin
  for r in
    select s.id, s.day_key, s.question_count, s.question_ids,
           s.started_at, s.created_at,
           p.user_id, p.question_presented_at
      from public.arena_sessions s
      join public.arena_session_participants p on p.session_id = s.id
     where s.session_type = 'daily'
       and s.status = 'in_progress'
       and p.forfeited = false
       and clock_timestamp() >=
           ((s.day_key + time '21:15') at time zone 'Africa/Lagos')
     order by s.day_key, s.created_at
     limit 200
  loop
    -- Serialise expiry against submissions and other finalisation.
    perform pg_advisory_xact_lock(
      hashtext('fixit-arena-user-day-' || r.user_id::text || '-' || r.day_key::text)
    );

    perform 1
      from public.arena_sessions
     where id = r.id
       and status = 'in_progress'
     for update;

    if not found then
      continue;
    end if;

    -- Insert zero-point timeout answers only for unanswered positions.
    insert into public.arena_answers(
      session_id, user_id, question_id, question_index,
      answer, is_correct, timed_out, presented_at
    )
    select
      r.id,
      r.user_id,
      r.question_ids[g.i + 1],
      g.i,
      null,
      false,
      true,
      coalesce(r.question_presented_at, r.started_at, r.created_at)
    from generate_series(0, r.question_count - 1) as g(i)
    where r.question_ids[g.i + 1] is not null
      and not exists (
        select 1
          from public.arena_answers a
         where a.session_id = r.id
           and a.user_id = r.user_id
           and a.question_index = g.i
      )
    on conflict (session_id, user_id, question_index) do nothing;

    update public.arena_session_participants p
       set answered_count = (
             select count(*)::integer
               from public.arena_answers a
              where a.session_id = r.id
                and a.user_id = r.user_id
           ),
           current_index = r.question_count,
           question_presented_at = null,
           last_seen_at = clock_timestamp()
     where p.session_id = r.id
       and p.user_id = r.user_id
       and not p.forfeited;

    -- The existing finaliser requires auth.uid(). Set the participant
    -- identity locally and restore the previous value even on failure.
    v_previous_sub := current_setting('request.jwt.claim.sub', true);

    perform set_config('request.jwt.claim.sub', r.user_id::text, true);

    begin
      perform public.arena_finish_session(r.id);
    exception when others then
      perform set_config(
        'request.jwt.claim.sub',
        coalesce(v_previous_sub, ''),
        true
      );
      raise;
    end;

    perform set_config(
      'request.jwt.claim.sub',
      coalesce(v_previous_sub, ''),
      true
    );

    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;

-- Only the scheduled database job should execute this function.
revoke all on function public.arena_expire_daily_sessions()
  from public, anon, authenticated;

-- Replace the named one-minute expiry job.
do $$
declare
  v_job record;
begin
  for v_job in
    select jobid
      from cron.job
     where jobname = 'fixit-arena-expire-daily-sessions'
  loop
    perform cron.unschedule(v_job.jobid);
  end loop;

  perform cron.schedule(
    'fixit-arena-expire-daily-sessions',
    '* * * * *',
    'select public.arena_expire_daily_sessions();'
  );
end;
$$;

commit;
