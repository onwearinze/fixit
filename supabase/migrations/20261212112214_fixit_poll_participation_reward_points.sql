-- Award two immediately-qualified points for each successful civic poll ballot.
create or replace function public.cast_poll_vote(p_poll_id uuid, p_candidate_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_profile public.profiles%rowtype;
  v_poll public.voting_polls%rowtype;
  v_gender text;
begin
  if auth.uid() is null then raise exception 'Sign in before voting.'; end if;
  select * into v_profile from public.profiles where id=auth.uid() for share;
  if not found or not v_profile.locality_verified or v_profile.locality_verification_level='none' then
    raise exception 'Only users with verified localities can vote.';
  end if;
  select gender into v_gender from public.profile_demographics where user_id=auth.uid();
  select * into v_poll from public.voting_polls where id=p_poll_id and status='published' for share;
  if not found then raise exception 'This poll is not available.'; end if;
  if now()<v_poll.starts_at then raise exception 'Voting has not opened yet.'; end if;
  if now()>=v_poll.ends_at then raise exception 'Voting has closed.'; end if;

  if v_poll.geographic_scope='state'
     and lower(trim(v_profile.state))<>lower(trim(v_poll.state)) then
    raise exception 'This poll is restricted to verified residents of the selected state.';
  elsif v_poll.geographic_scope='lga'
     and (lower(trim(v_profile.state))<>lower(trim(v_poll.state))
       or lower(trim(v_profile.lga))<>lower(trim(v_poll.lga))) then
    raise exception 'This poll is restricted to verified residents of the selected LGA.';
  elsif v_poll.geographic_scope='community'
     and (v_profile.locality_verification_level<>'community'
       or lower(trim(v_profile.state))<>lower(trim(v_poll.state))
       or lower(trim(v_profile.lga))<>lower(trim(v_poll.lga))
       or lower(trim(v_profile.community))<>lower(trim(v_poll.community))) then
    raise exception 'Community polls require community-level verification in the selected community.';
  end if;

  if not exists(select 1 from public.voting_candidates c where c.id=p_candidate_id and c.poll_id=p_poll_id) then
    raise exception 'Select a valid candidate or option for this poll.';
  end if;

  insert into public.voting_ballots(poll_id,candidate_id,user_id,gender_snapshot,state_snapshot,lga_snapshot,community_snapshot)
  values(p_poll_id,p_candidate_id,auth.uid(),v_gender,v_profile.state,v_profile.lga,v_profile.community);

  insert into public.community_points_ledger(user_id,points,event_type,idempotency_key,details)
  values(auth.uid(),2,'poll_vote','poll-vote:'||p_poll_id::text||':'||auth.uid()::text,
    jsonb_build_object('poll_id',p_poll_id,'qualification','automatic','reason','cast_poll_ballot'))
  on conflict(idempotency_key) do nothing;

  return jsonb_build_object('success',true,'message','Your vote has been recorded. 2 automatically qualified reward points have been added.');
exception when unique_violation then
  raise exception 'You have already voted in this poll. Each verified account may cast one ballot.';
end;
$function$;
revoke all on function public.cast_poll_vote(uuid,uuid) from public,anon;
grant execute on function public.cast_poll_vote(uuid,uuid) to authenticated;
