-- Exclude FixIt administrators from public Arena rankings and expose today's completion state.
begin;

create or replace function public.arena_get_leaderboard(p_scope text,p_state text default null)
returns table("position" bigint,display_name text,public_id text,total_score bigint,total_elapsed_seconds bigint)
language plpgsql security definer set search_path=''
as $function$
begin
 if auth.uid() is null then raise exception 'Sign in to view Arena rankings.'; end if;
 if p_scope not in ('national','state') then raise exception 'Invalid leaderboard scope.'; end if;
 if p_scope='state' and nullif(trim(p_state),'') is null then raise exception 'A state is required for state rankings.'; end if;
 return query
 with totals as (
  select p.user_id,sum(p.score)::bigint total_score,
         sum(extract(epoch from (s.completed_at-s.started_at)))::bigint total_elapsed_seconds
    from public.arena_session_participants p
    join public.arena_sessions s on s.id=p.session_id
   where s.session_type='daily' and s.status='completed' and not p.forfeited
     and extract(year from s.day_key)=extract(year from (now() at time zone 'Africa/Lagos'))
     and (p_scope='national' or (p_scope='state' and p.state=p_state))
   group by p.user_id
 ), ranked as (
  select row_number() over(order by t.total_score desc,t.total_elapsed_seconds asc,pr.created_at asc) position,
         t.user_id,pr.display_name,pr.public_id,t.total_score,t.total_elapsed_seconds
    from totals t join public.profiles pr on pr.id=t.user_id
   where pr.role <> 'admin'
 )
 select ranked.position,ranked.display_name,ranked.public_id,ranked.total_score,ranked.total_elapsed_seconds
   from ranked order by ranked.position limit 25;
end
$function$;

create or replace function public.arena_get_personal_rank(p_scope text,p_state text default null)
returns table("position" bigint,display_name text,public_id text,total_score bigint,total_elapsed_seconds bigint)
language plpgsql security definer set search_path=''
as $function$
begin
 if auth.uid() is null then raise exception 'Sign in to view your Arena position.'; end if;
 if p_scope not in ('national','state') then raise exception 'Invalid leaderboard scope.'; end if;
 if p_scope='state' and nullif(trim(p_state),'') is null then raise exception 'A state is required for state rankings.'; end if;
 return query
 with totals as (
  select p.user_id,sum(p.score)::bigint total_score,
         sum(extract(epoch from (s.completed_at-s.started_at)))::bigint total_elapsed_seconds
    from public.arena_session_participants p
    join public.arena_sessions s on s.id=p.session_id
   where s.session_type='daily' and s.status='completed' and not p.forfeited
     and extract(year from s.day_key)=extract(year from (now() at time zone 'Africa/Lagos'))
     and (p_scope='national' or (p_scope='state' and p.state=p_state))
   group by p.user_id
 ), ranked as (
  select row_number() over(order by t.total_score desc,t.total_elapsed_seconds asc,pr.created_at asc) position,
         t.user_id,pr.display_name,pr.public_id,t.total_score,t.total_elapsed_seconds
    from totals t join public.profiles pr on pr.id=t.user_id
   where pr.role <> 'admin'
 )
 select ranked.position,ranked.display_name,ranked.public_id,ranked.total_score,ranked.total_elapsed_seconds
   from ranked where ranked.user_id=auth.uid();
end
$function$;

create or replace function public.arena_get_daily_status()
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare
 v_uid uuid:=auth.uid();
 v_status text;
 v_score integer;
 v_answered integer;
 v_total integer;
begin
 if v_uid is null then raise exception 'Sign in to view your Daily Challenge status.'; end if;
 select s.status,p.score,p.answered_count,s.question_count
   into v_status,v_score,v_answered,v_total
   from public.arena_sessions s
   join public.arena_session_participants p on p.session_id=s.id
  where s.session_type='daily'
    and s.day_key=(now() at time zone 'Africa/Lagos')::date
    and p.user_id=v_uid
  order by s.created_at desc
  limit 1;
 if not found then
  return jsonb_build_object('completed',false,'status','not_started','score',0,'total',15);
 end if;
 return jsonb_build_object(
  'completed',v_status='completed',
  'status',v_status,
  'score',coalesce(v_score,0),
  'answered',coalesce(v_answered,0),
  'total',coalesce(v_total,15)
 );
end
$function$;

revoke all on function public.arena_get_daily_status() from public,anon;
grant execute on function public.arena_get_daily_status() to authenticated;
commit;
