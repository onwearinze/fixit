-- Secure FixIt Arena session recovery: return participant-scoped recovery data
-- through the authenticated RPC rather than widening direct table privileges.
begin;

create or replace function public.arena_resume_active_session()
returns jsonb
language plpgsql
security definer
set search_path=''
as $function$
declare
  v_uid uuid := auth.uid();
  v_s public.arena_sessions%rowtype;
  v_p public.arena_session_participants%rowtype;
  v_qid uuid;
  v_elapsed numeric;
  v_remaining integer;
  v_owner boolean;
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
  v_owner := (v_s.owner_id = v_uid);

  select * into v_p from public.arena_session_participants
   where session_id=v_s.id and user_id=v_uid for update;
  if not found then return jsonb_build_object('found',false); end if;

  if v_s.status in ('completed','forfeited','expired') or v_p.forfeited then
    return jsonb_build_object(
      'found',true,'status',v_s.status,'session_id',v_s.id,
      'session_type',v_s.session_type,'track',v_s.track,
      'question_count',v_s.question_count,'question_ids',v_s.question_ids,
      'current_index',v_p.current_index,'score',v_p.score,
      'is_owner',v_owner,
      'invite_code',case when v_owner then v_s.invite_code else null end,
      'result_only',true
    );
  end if;

  if v_s.status='waiting' then
    return jsonb_build_object(
      'found',true,'status','waiting','session_id',v_s.id,
      'session_type',v_s.session_type,'track',v_s.track,
      'question_count',v_s.question_count,'question_ids',v_s.question_ids,
      'current_index',v_p.current_index,'is_owner',v_owner,
      'invite_code',case when v_owner then v_s.invite_code else null end,
      'result_only',false
    );
  end if;

  if v_p.current_index >= v_s.question_count then
    return jsonb_build_object(
      'found',true,'status','in_progress','session_id',v_s.id,
      'session_type',v_s.session_type,'track',v_s.track,
      'question_count',v_s.question_count,'question_ids',v_s.question_ids,
      'current_index',v_p.current_index,'score',v_p.score,
      'is_owner',v_owner,
      'invite_code',case when v_owner then v_s.invite_code else null end,
      'result_only',true
    );
  end if;

  v_qid := v_s.question_ids[v_p.current_index+1];
  if v_p.question_presented_at is not null then
    v_elapsed := extract(epoch from (clock_timestamp()-v_p.question_presented_at));
    if v_elapsed >= 50 then
      insert into public.arena_answers(session_id,user_id,question_id,question_index,answer,is_correct,timed_out,presented_at)
      values(v_s.id,v_uid,v_qid,v_p.current_index,null,false,true,v_p.question_presented_at)
      on conflict(session_id,user_id,question_index) do nothing;
      update public.arena_session_participants
         set current_index=current_index+1,
             answered_count=answered_count+1,
             question_presented_at=null,
             last_seen_at=clock_timestamp()
       where session_id=v_s.id and user_id=v_uid
         and current_index=v_p.current_index;
      v_p.current_index := v_p.current_index+1;
      v_p.question_presented_at := null;
      if v_p.current_index >= v_s.question_count then
        return jsonb_build_object(
          'found',true,'status','in_progress','session_id',v_s.id,
          'session_type',v_s.session_type,'track',v_s.track,
          'question_count',v_s.question_count,'question_ids',v_s.question_ids,
          'current_index',v_p.current_index,'score',v_p.score,
          'is_owner',v_owner,
          'invite_code',case when v_owner then v_s.invite_code else null end,
          'result_only',true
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
    'question_count',v_s.question_count,'question_ids',v_s.question_ids,
    'current_index',v_p.current_index,'question_id',v_qid,
    'remaining_seconds',coalesce(v_remaining,50),
    'is_owner',v_owner,
    'invite_code',case when v_owner then v_s.invite_code else null end,
    'result_only',false
  );
end
$function$;

revoke all on function public.arena_resume_active_session() from public,anon;
grant execute on function public.arena_resume_active_session() to authenticated;
commit;
