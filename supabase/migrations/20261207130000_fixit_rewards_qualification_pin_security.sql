-- Rewards hardening: current-outcome qualification, idempotent internal transfers,
-- user withdrawal PIN setup/verification, and AAL2-gated admin RLS policies.
-- Development only. Review against the target Supabase schema before applying.

create table if not exists public.fixit_withdrawal_pins (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  pin_hash text not null,
  failed_attempts integer not null default 0 check (failed_attempts >= 0),
  locked_until timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.fixit_withdrawal_pins enable row level security;
revoke all on public.fixit_withdrawal_pins from public, anon, authenticated;

create table if not exists public.fixit_points_transfer_requests (
  id uuid primary key,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  points integer not null check(points > 0),
  created_at timestamptz not null default now(),
  unique(sender_id,id)
);
alter table public.fixit_points_transfer_requests enable row level security;
revoke all on public.fixit_points_transfer_requests from public, anon, authenticated;
drop policy if exists "users read own points transfer requests" on public.fixit_points_transfer_requests;
create policy "users read own points transfer requests"
on public.fixit_points_transfer_requests for select to authenticated
using(sender_id=auth.uid() or recipient_id=auth.uid());

-- Email must be verified and the account must have been freshly authenticated.
create or replace function public.set_my_withdrawal_pin(p_pin text,p_confirm_pin text)
returns jsonb language plpgsql security definer set search_path=public,auth,extensions as $$
declare v_email_confirmed timestamptz; v_auth_time bigint;
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  if p_pin !~ '^[0-9]{4}$' or p_confirm_pin is distinct from p_pin then
    raise exception 'PIN must contain exactly four matching digits.';
  end if;
  select email_confirmed_at into v_email_confirmed from auth.users where id=auth.uid();
  v_auth_time:=nullif(auth.jwt()->>'auth_time','')::bigint;
  if v_email_confirmed is null then raise exception 'Verify your email before setting a withdrawal PIN.'; end if;
  if v_auth_time is null or to_timestamp(v_auth_time)<now()-interval '10 minutes' then
    raise exception 'For security, sign in again before setting or changing your PIN.';
  end if;
  insert into public.fixit_withdrawal_pins(user_id,pin_hash,failed_attempts,locked_until,updated_at)
  values(auth.uid(),extensions.crypt(p_pin,extensions.gen_salt('bf',12)),0,null,now())
  on conflict(user_id) do update set pin_hash=excluded.pin_hash,failed_attempts=0,locked_until=null,updated_at=now();
  return jsonb_build_object('success',true,'message','Withdrawal PIN saved securely.');
end $$;
revoke all on function public.set_my_withdrawal_pin(text,text) from public,anon;
grant execute on function public.set_my_withdrawal_pin(text,text) to authenticated;

create or replace function public.verify_my_withdrawal_pin(p_pin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare p public.fixit_withdrawal_pins%rowtype;
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  if p_pin !~ '^[0-9]{4}$' then raise exception 'Enter your four-digit PIN.'; end if;
  select * into p from public.fixit_withdrawal_pins where user_id=auth.uid() for update;
  if not found then raise exception 'Set up your withdrawal PIN first.'; end if;
  if p.locked_until is not null and p.locked_until>now() then
    raise exception 'PIN verification is temporarily locked. Try again later.';
  end if;
  if extensions.crypt(p_pin,p.pin_hash)=p.pin_hash then
    update public.fixit_withdrawal_pins set failed_attempts=0,locked_until=null where user_id=auth.uid();
    return jsonb_build_object('success',true,'verified',true);
  end if;
  update public.fixit_withdrawal_pins
    set failed_attempts=case when locked_until is not null and locked_until<=now() then 1 else failed_attempts+1 end,
        locked_until=case when (case when locked_until is not null and locked_until<=now() then 1 else failed_attempts+1 end)>=5 then now()+interval '15 minutes' else null end
    where user_id=auth.uid();
  return jsonb_build_object('success',false,'verified',false,'message','Incorrect PIN.');
end $$;
revoke all on function public.verify_my_withdrawal_pin(text) from public,anon;
grant execute on function public.verify_my_withdrawal_pin(text) to authenticated;

-- A private qualification calculation: immutable ledger history, current report outcome.
create or replace function public.fixit_user_qualifying_points(p_user_id uuid)
returns bigint language sql stable security definer set search_path=public as $$
  with lots as (
    select l.report_id,
      coalesce(l.details->>'origin_event_type',l.event_type) as origin_event_type,
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) as origin_user_id,
      sum(l.points)::bigint as amount
    from public.community_points_ledger l
    where l.user_id=p_user_id and l.report_id is not null
    group by l.report_id,
      coalesce(l.details->>'origin_event_type',l.event_type),
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
  )
  select coalesce(sum(case
    when n.status::text in ('verified','verified_qualified') then lots.amount
    when n.status::text='rejected'
      and lots.origin_event_type in ('challenge_submitted','challenge_upheld')
      and exists(select 1 from public.need_votes v
        where v.need_id=n.id and v.user_id=lots.origin_user_id and v.vote::text='challenge')
      then lots.amount
    else 0 end),0)::bigint
  from lots join public.needs n on n.id=lots.report_id
$$;
revoke all on function public.fixit_user_qualifying_points(uuid) from public,anon,authenticated;

create or replace function public.get_my_reward_summary()
returns jsonb language plpgsql stable security invoker set search_path=public as $$
declare earned bigint; qualifying bigint; pubid text; recent jsonb; badge_name text;
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  select coalesce(sum(points),0)::bigint into earned
    from public.community_points_ledger where user_id=auth.uid();
  qualifying:=public.fixit_user_qualifying_points(auth.uid());
  select public_id into pubid from public.profiles where id=auth.uid();
  select public.community_badge_for_points(qualifying) into badge_name;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'points',points,'event_type',event_type,
    'created_at',created_at,'details',details) order by created_at desc),'[]'::jsonb)
    into recent from (select * from public.community_points_ledger
      where user_id=auth.uid() order by created_at desc limit 20) x;
  return jsonb_build_object('earned_points',earned,'qualifying_points',qualifying,
    'badge',badge_name,'public_id',pubid,'recent',recent);
end $$;
grant execute on function public.get_my_reward_summary() to authenticated;

-- Keep the public badge in sync with qualifying points, not total ledger points.
create or replace function public.fixit_refresh_qualifying_badge(p_user_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare q bigint;
begin
  if p_user_id is null then return; end if;
  q:=public.fixit_user_qualifying_points(p_user_id);
  insert into public.community_badge_public(user_id,badge,updated_at)
  values(p_user_id,public.community_badge_for_points(q),now())
  on conflict(user_id) do update set badge=excluded.badge,updated_at=excluded.updated_at;
end $$;
revoke all on function public.fixit_refresh_qualifying_badge(uuid) from public,anon,authenticated;

create or replace function public.fixit_refresh_badge_after_ledger()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='DELETE' then perform public.fixit_refresh_qualifying_badge(old.user_id); return old; end if;
  perform public.fixit_refresh_qualifying_badge(new.user_id);
  if tg_op='UPDATE' and old.user_id is distinct from new.user_id then
    perform public.fixit_refresh_qualifying_badge(old.user_id);
  end if;
  return new;
end $$;
revoke all on function public.fixit_refresh_badge_after_ledger() from public,anon,authenticated;
drop trigger if exists fixit_qualifying_badge_ledger_sync on public.community_points_ledger;
create trigger fixit_qualifying_badge_ledger_sync
after insert or update or delete on public.community_points_ledger
for each row execute function public.fixit_refresh_badge_after_ledger();

create or replace function public.fixit_refresh_badges_after_report_status()
returns trigger language plpgsql security definer set search_path=public as $$
declare v_user uuid;
begin
  if old.status is distinct from new.status then
    for v_user in select distinct user_id from public.community_points_ledger where report_id=new.id loop
      perform public.fixit_refresh_qualifying_badge(v_user);
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.fixit_refresh_badges_after_report_status() from public,anon,authenticated;
drop trigger if exists fixit_qualifying_badge_status_sync on public.needs;
create trigger fixit_qualifying_badge_status_sync
after update of status on public.needs for each row
execute function public.fixit_refresh_badges_after_report_status();

-- Idempotent, serialised transfers; both accounts are locked in deterministic order.
create or replace function public.transfer_fixit_points(
  p_recipient_public_id text,p_points integer,p_request_id uuid
) returns jsonb language plpgsql security definer set search_path=public as $$
declare
  recipient uuid; lot record; remaining integer; take_amount integer; available bigint;
  flags_enabled boolean; sender_verified boolean; transfer_ref uuid:=p_request_id;
  existing public.fixit_points_transfer_requests%rowtype;
begin
  if auth.uid() is null then raise exception 'Sign in to transfer points.'; end if;
  if p_request_id is null then raise exception 'A transfer request reference is required.'; end if;
  if p_points is null or p_points<1 or p_points>100000 then
    raise exception 'Enter a transfer amount between 1 and 100,000 points.';
  end if;
  select * into existing from public.fixit_points_transfer_requests
    where id=p_request_id and sender_id=auth.uid();
  if found then
    return jsonb_build_object('success',true,'message','This transfer was already processed.','transfer_id',existing.id);
  end if;
  if exists(select 1 from public.fixit_feature_flags where key='rewards_emergency_stop' and enabled) then
    raise exception 'Reward transfers are temporarily paused.';
  end if;
  select enabled into flags_enabled from public.fixit_feature_flags where key='points_transfers_enabled';
  if coalesce(flags_enabled,false)=false then raise exception 'Points transfers are not currently available.'; end if;
 if not exists(select 1 from public.fixit_feature_flags where key='public_id_enabled' and enabled) then raise exception 'Public FixIt IDs are currently disabled.'; end if;
  select locality_verified into sender_verified from public.profiles where id=auth.uid();
  if not coalesce(sender_verified,false) then raise exception 'Your locality must be verified before transferring points.'; end if;
  select id into recipient from public.profiles where public_id=upper(trim(p_recipient_public_id));
  if recipient is null then raise exception 'That FixIt ID could not be found.'; end if;
  if recipient=auth.uid() then raise exception 'You cannot transfer points to yourself.'; end if;
  perform pg_advisory_xact_lock(hashtextextended(least(auth.uid()::text,recipient::text),0));
  perform pg_advisory_xact_lock(hashtextextended(greatest(auth.uid()::text,recipient::text),0));
  -- Recheck idempotency after acquiring locks.
  select * into existing from public.fixit_points_transfer_requests
    where id=p_request_id and sender_id=auth.uid();
  if found then return jsonb_build_object('success',true,'message','This transfer was already processed.','transfer_id',existing.id); end if;
  with lots as (
    select l.report_id,
      coalesce(l.details->>'origin_event_type',l.event_type) origin_event_type,
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) origin_user_id,
      sum(l.points)::bigint amount
    from public.community_points_ledger l join public.needs n on n.id=l.report_id
    where l.user_id=auth.uid() and (
      n.status::text in ('verified','verified_qualified') or
      (n.status::text='rejected'
       and coalesce(l.details->>'origin_event_type',l.event_type) in ('challenge_submitted','challenge_upheld')
       and exists(select 1 from public.need_votes v where v.need_id=n.id
         and v.user_id=coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
         and v.vote::text='challenge')))
    group by l.report_id,
      coalesce(l.details->>'origin_event_type',l.event_type),
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
    having sum(l.points)>0
  ) select coalesce(sum(amount),0) into available from lots;
  if available<p_points then raise exception 'Insufficient qualifying points. Under-review reports and rejected support do not qualify.'; end if;
  insert into public.fixit_points_transfer_requests(id,sender_id,recipient_id,points)
  values(p_request_id,auth.uid(),recipient,p_points);
  remaining:=p_points;
  for lot in
    select l.report_id,
      coalesce(l.details->>'origin_event_type',l.event_type) origin_event_type,
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) origin_user_id,
      sum(l.points)::bigint amount
    from public.community_points_ledger l join public.needs n on n.id=l.report_id
    where l.user_id=auth.uid() and (
      n.status::text in ('verified','verified_qualified') or
      (n.status::text='rejected'
       and coalesce(l.details->>'origin_event_type',l.event_type) in ('challenge_submitted','challenge_upheld')
       and exists(select 1 from public.need_votes v where v.need_id=n.id
         and v.user_id=coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
         and v.vote::text='challenge')))
    group by l.report_id,
      coalesce(l.details->>'origin_event_type',l.event_type),
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
    having sum(l.points)>0 order by l.report_id,origin_event_type
  loop
    exit when remaining<=0;
    take_amount:=least(remaining::bigint,lot.amount)::integer;
    insert into public.community_points_ledger(user_id,points,event_type,report_id,related_user_id,idempotency_key,details)
    values(auth.uid(),-take_amount,'points_transfer_out',lot.report_id,recipient,
      'transfer-out:'||transfer_ref||':'||lot.report_id||':'||lot.origin_event_type,
      jsonb_build_object('origin_event_type',lot.origin_event_type,'origin_user_id',lot.origin_user_id,'transfer_ref',transfer_ref));
    insert into public.community_points_ledger(user_id,points,event_type,report_id,related_user_id,idempotency_key,details)
    values(recipient,take_amount,'points_transfer_in',lot.report_id,auth.uid(),
      'transfer-in:'||transfer_ref||':'||lot.report_id||':'||lot.origin_event_type,
      jsonb_build_object('origin_event_type',lot.origin_event_type,'origin_user_id',lot.origin_user_id,'transfer_ref',transfer_ref));
    remaining:=remaining-take_amount;
  end loop;
  if remaining<>0 then raise exception 'The qualifying balance changed. No transfer was completed; retry.'; end if;
  return jsonb_build_object('success',true,'message','Qualifying points transferred successfully.','transfer_id',transfer_ref);
end $$;
revoke all on function public.transfer_fixit_points(text,integer,uuid) from public,anon;
grant execute on function public.transfer_fixit_points(text,integer,uuid) to authenticated;
-- Remove the old two-argument entry point so clients cannot use a non-idempotent path.
revoke all on function public.transfer_fixit_points(text,integer) from public,anon,authenticated;

-- Enforce AAL2 on every existing RLS policy whose administrative branch uses is_admin().
-- Non-admin owner branches remain intact; only the is_admin() branch is strengthened.
do $$
declare p record; q text; w text; roles_sql text;
begin
  for p in
    select schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check
    from pg_policies
    where schemaname in ('public','storage')
      and (coalesce(qual,'') ilike '%is_admin(%' or coalesce(with_check,'') ilike '%is_admin(%')
  loop
    q:=p.qual; w:=p.with_check;
    if q is not null then
      q:=regexp_replace(q,'public\.is_admin\(\)','(public.is_admin() AND coalesce(auth.jwt()->>''aal'',''aal1'')=''aal2'')','gi');
      q:=regexp_replace(q,'(^|[^.[:alnum:]_])is_admin\(\)','\1(is_admin() AND coalesce(auth.jwt()->>''aal'',''aal1'')=''aal2'')','gi');
    end if;
    if w is not null then
      w:=regexp_replace(w,'public\.is_admin\(\)','(public.is_admin() AND coalesce(auth.jwt()->>''aal'',''aal1'')=''aal2'')','gi');
      w:=regexp_replace(w,'(^|[^.[:alnum:]_])is_admin\(\)','\1(is_admin() AND coalesce(auth.jwt()->>''aal'',''aal1'')=''aal2'')','gi');
    end if;
    select string_agg(case when r='public' then 'public' else quote_ident(r) end,',')
      into roles_sql from unnest(p.roles) r;
    execute format('drop policy %I on %I.%I',p.policyname,p.schemaname,p.tablename);
    execute format('create policy %I on %I.%I as %s for %s to %s%s%s',
      p.policyname,p.schemaname,p.tablename,lower(p.permissive),p.cmd,roles_sql,
      case when q is not null then ' using ('||q||')' else '' end,
      case when w is not null then ' with check ('||w||')' else '' end);
  end loop;
end $$;

-- Sensitive admin feature changes require a fresh AAL2 session and are audited.
-- Token-related switches remain permanently OFF in this release.
update public.fixit_feature_flags set enabled=false
where key in ('fix_conversion_phase1_enabled','fix_conversion_phase2_enabled',
              'internal_fix_transfers_enabled','wallet_connection_enabled',
              'external_fix_withdrawals_enabled');


-- Explicit AAL2 checks in legacy SECURITY DEFINER administrator RPCs.
CREATE OR REPLACE FUNCTION public.delete_need_admin(p_need_id uuid,p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='public' AS $$
DECLARE v_need public.needs%ROWTYPE;
BEGIN
 IF NOT public.is_admin() OR coalesce(auth.jwt()->>'aal','aal1')<>'aal2' THEN RAISE EXCEPTION 'Administrator access required.'; END IF;
 SELECT * INTO v_need FROM public.needs WHERE id=p_need_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Report not found or already deleted.'; END IF;
 IF EXISTS(SELECT 1 FROM public.interventions WHERE need_id=p_need_id) OR EXISTS(SELECT 1 FROM public.referrals WHERE need_id=p_need_id) THEN RAISE EXCEPTION 'This report has linked interventions or government referrals. Close or detach those records before deleting the report.'; END IF;
 INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details) VALUES(auth.uid(),'admin_deleted_report','need',p_need_id,jsonb_build_object('title',v_need.title,'state',v_need.state,'lga',v_need.lga,'reason',nullif(trim(coalesce(p_reason,'')),'')));
 DELETE FROM public.needs WHERE id=p_need_id;
 RETURN jsonb_build_object('success',true,'message','Report and its dependent votes, challenges and milestones were deleted.');
END; $$;

CREATE OR REPLACE FUNCTION public.delete_voting_poll_admin(p_poll_id uuid,p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='public' AS $$
DECLARE v_poll public.voting_polls%ROWTYPE; ballot_count integer;
BEGIN
 IF NOT public.is_admin() OR coalesce(auth.jwt()->>'aal','aal1')<>'aal2' THEN RAISE EXCEPTION 'Administrator access required.'; END IF;
 SELECT * INTO v_poll FROM public.voting_polls WHERE id=p_poll_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Voting poll not found or already deleted.'; END IF;
 SELECT count(*) INTO ballot_count FROM public.voting_ballots WHERE poll_id=p_poll_id;
 INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details) VALUES(auth.uid(),'admin_deleted_voting_poll','voting_poll',p_poll_id,jsonb_build_object('title',v_poll.title,'status',v_poll.status,'ballots_removed',ballot_count,'reason',nullif(trim(coalesce(p_reason,'')),'')));
 DELETE FROM public.voting_ballots WHERE poll_id=p_poll_id; DELETE FROM public.voting_candidates WHERE poll_id=p_poll_id; DELETE FROM public.voting_polls WHERE id=p_poll_id;
 RETURN jsonb_build_object('success',true,'message','Voting process and its ballots and options were permanently deleted. The deletion was recorded in the audit log.');
END; $$;

CREATE OR REPLACE FUNCTION public.review_volunteer_application(
  p_application_id uuid, p_decision text, p_note text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_app public.volunteer_applications%ROWTYPE; v_count integer;
BEGIN
  IF NOT public.is_admin() OR coalesce(auth.jwt()->>'aal','aal1')<>'aal2' THEN RAISE EXCEPTION 'Administrator access required.'; END IF;
  IF p_decision NOT IN ('approved','rejected','revoked') THEN RAISE EXCEPTION 'Invalid volunteer decision.'; END IF;
  SELECT * INTO v_app FROM public.volunteer_applications WHERE id=p_application_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Volunteer application not found.'; END IF;
  IF p_decision='approved' THEN
    IF v_app.status<>'pending' THEN RAISE EXCEPTION 'Only pending applications can be approved.'; END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(lower(v_app.state)||'|'||lower(v_app.lga),0));
    SELECT count(*) INTO v_count FROM public.volunteer_applications
    WHERE lower(state)=lower(v_app.state) AND lower(lga)=lower(v_app.lga) AND status='approved';
    IF v_count >= 5 THEN RAISE EXCEPTION 'The five-volunteer quota for this LGA has been filled.'; END IF;
    UPDATE public.profiles SET role='volunteer'::public.fixit_role, updated_at=now()
    WHERE id=v_app.user_id AND role='user'::public.fixit_role;
    IF NOT FOUND THEN RAISE EXCEPTION 'Applicant no longer has an eligible citizen account.'; END IF;
  ELSIF p_decision='rejected' AND v_app.status<>'pending' THEN
    RAISE EXCEPTION 'Only pending applications can be rejected.';
  ELSIF p_decision='revoked' AND v_app.status<>'approved' THEN
    RAISE EXCEPTION 'Only an approved volunteer can be revoked.';
  END IF;
  UPDATE public.volunteer_applications
  SET status=p_decision, reviewed_by=auth.uid(), reviewed_at=now(),
      review_note=NULLIF(trim(COALESCE(p_note,'')),''), updated_at=now()
  WHERE id=p_application_id;
  IF p_decision='revoked' THEN
    UPDATE public.profiles SET role='user'::public.fixit_role, updated_at=now()
    WHERE id=v_app.user_id AND role='volunteer'::public.fixit_role;
  END IF;
  RETURN jsonb_build_object('success',true,'message',
    CASE p_decision WHEN 'approved' THEN 'Volunteer approved.' WHEN 'rejected' THEN 'Application rejected. The applicant cannot reapply for this LGA.' ELSE 'Volunteer access revoked. The LGA position is available again.' END);
END;
$$;

CREATE OR REPLACE FUNCTION public.get_poll_results(p_poll_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_poll public.voting_polls%ROWTYPE; v_results jsonb; v_total bigint;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sign in to view poll results.'; END IF;
  SELECT * INTO v_poll FROM public.voting_polls WHERE id=p_poll_id AND status='published';
  IF NOT FOUND THEN RAISE EXCEPTION 'Poll not found.'; END IF;
  SELECT count(*) INTO v_total FROM public.voting_ballots WHERE poll_id=p_poll_id;
  IF NOT public.is_admin() OR coalesce(auth.jwt()->>'aal','aal1')<>'aal2' THEN
    IF NOT public.has_voted_in_poll(p_poll_id) THEN RAISE EXCEPTION 'Cast your ballot before viewing results.'; END IF;
    IF v_total<20 THEN RAISE EXCEPTION 'Results will appear to participants after at least 20 votes have been cast.'; END IF;
  END IF;
  SELECT jsonb_build_object(
    'total_votes',v_total,
    'candidates',COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'candidate_id',c.id,'candidate_name',c.candidate_name,'party_name',c.party_name,
      'party_logo_url',c.party_logo_url,
      'votes',COALESCE((SELECT count(*) FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id),0),
      'gender',COALESCE((SELECT jsonb_object_agg(g.gender_label,g.vote_count) FROM (
        SELECT CASE gender_snapshot WHEN 'male' THEN 'Male' WHEN 'female' THEN 'Female' ELSE 'Prefer not to say / Not provided' END gender_label,count(*) vote_count
        FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY 1 HAVING count(*)>=5) g),'{}'::jsonb),
      'states',COALESCE((SELECT jsonb_object_agg(x.state_name,x.vote_count) FROM (
        SELECT state_snapshot state_name,count(*) vote_count FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY state_snapshot HAVING count(*)>=5) x),'{}'::jsonb),
      'lgas',COALESCE((SELECT jsonb_object_agg(x.lga_name,x.vote_count) FROM (
        SELECT lga_snapshot lga_name,count(*) vote_count FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id GROUP BY lga_snapshot HAVING count(*)>=5) x),'{}'::jsonb)
    ) ORDER BY (SELECT count(*) FROM public.voting_ballots b WHERE b.poll_id=p_poll_id AND b.candidate_id=c.id) DESC,c.candidate_name)
    FROM public.voting_candidates c WHERE c.poll_id=p_poll_id),'[]'::jsonb)
  ) INTO v_results;
  RETURN v_results;
END;
$$;

CREATE OR REPLACE FUNCTION public.review_govrep_application(p_application_id uuid,p_decision text,p_note text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_app public.govrep_applications%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() OR coalesce(auth.jwt()->>'aal','aal1')<>'aal2' THEN RAISE EXCEPTION 'Only an administrator can review government representative applications.'; END IF;
 IF p_decision NOT IN ('approved','rejected','revoked') THEN RAISE EXCEPTION 'Invalid application decision.'; END IF;
 SELECT * INTO v_app FROM public.govrep_applications WHERE id=p_application_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Application not found.'; END IF;
 IF p_decision='revoked' AND v_app.status<>'approved' THEN RAISE EXCEPTION 'Only an approved representative can be revoked.'; END IF;
 UPDATE public.govrep_applications SET status=p_decision,reviewed_by=auth.uid(),reviewed_at=now(),review_note=NULLIF(trim(coalesce(p_note,'')),''),updated_at=now() WHERE id=p_application_id;
 IF p_decision='approved' THEN UPDATE public.profiles SET role='govrep' WHERE id=v_app.user_id;
 ELSE UPDATE public.profiles SET role='user' WHERE id=v_app.user_id AND role='govrep'; END IF;
 INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details)
 VALUES(auth.uid(),'govrep_application_'||p_decision,'govrep_application',p_application_id,jsonb_build_object('user_id',v_app.user_id,'state',v_app.state,'note',p_note));
 RETURN jsonb_build_object('success',true,'status',p_decision);
END;$fn$;


alter table public.fixit_feature_flags add column if not exists implementation_ready boolean not null default false;
update public.fixit_feature_flags set implementation_ready=true
where key in ('rewards_profile_enabled','public_id_enabled','fix_token_display_enabled','points_transfers_enabled','rewards_emergency_stop');
update public.fixit_feature_flags set implementation_ready=false,enabled=false
where key in ('withdrawal_pin_enabled','fix_conversion_phase1_enabled','fix_conversion_phase2_enabled',
              'internal_fix_transfers_enabled','wallet_connection_enabled','external_fix_withdrawals_enabled');

create or replace function public.set_fixit_feature_flag(p_key text,p_enabled boolean)
returns jsonb language plpgsql security definer set search_path=public,auth as $$
declare old_row public.fixit_feature_flags%rowtype; new_row public.fixit_feature_flags%rowtype;
begin
 if auth.uid() is null or not public.is_admin() or coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then
   raise exception 'Administrator authenticator verification (AAL2) is required.';
 end if;
 select * into old_row from public.fixit_feature_flags where key=p_key for update;
 if not found then raise exception 'Unknown feature switch.'; end if;
 if p_enabled and not old_row.implementation_ready then
   raise exception 'This feature is not implemented and security-approved in the current release.';
 end if;
 if p_key in ('fix_conversion_phase1_enabled','fix_conversion_phase2_enabled',
              'internal_fix_transfers_enabled','wallet_connection_enabled','external_fix_withdrawals_enabled') then
   raise exception 'Solana token features are excluded from this release.';
 end if;
 if old_row.sensitive and p_enabled and exists(select 1 from public.fixit_feature_flags where key='rewards_emergency_stop' and enabled) and p_key<>'rewards_emergency_stop' then
   raise exception 'Disable the rewards emergency stop before enabling a sensitive feature.';
 end if;
 update public.fixit_feature_flags set enabled=p_enabled,updated_at=now(),updated_by=auth.uid()
 where key=p_key returning * into new_row;
 insert into public.fixit_admin_audit_log(actor_id,action,target_key,old_value,new_value)
 values(auth.uid(),'feature_flag_changed',p_key,jsonb_build_object('enabled',old_row.enabled),
        jsonb_build_object('enabled',new_row.enabled));
 return jsonb_build_object('key',new_row.key,'enabled',new_row.enabled,'updated_at',new_row.updated_at);
end $$;
revoke all on function public.set_fixit_feature_flag(text,boolean) from public,anon;
grant execute on function public.set_fixit_feature_flag(text,boolean) to authenticated;

create or replace function public.get_my_reward_summary()
returns jsonb language plpgsql stable security invoker set search_path=public as $$
declare earned bigint; balance bigint; qualifying bigint; pubid text; recent jsonb; badge_name text;
begin
 if auth.uid() is null then raise exception 'Sign in first.'; end if;
 select coalesce(sum(points) filter(where event_type not in ('points_transfer_in','points_transfer_out')),0)::bigint,
        coalesce(sum(points),0)::bigint
 into earned,balance from public.community_points_ledger where user_id=auth.uid();
 qualifying:=public.fixit_user_qualifying_points(auth.uid());
 select public_id into pubid from public.profiles where id=auth.uid();
 select public.community_badge_for_points(qualifying) into badge_name;
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'points',points,'event_type',event_type,
   'created_at',created_at,'details',details) order by created_at desc),'[]'::jsonb)
 into recent from (select * from public.community_points_ledger
   where user_id=auth.uid() order by created_at desc limit 20) x;
 return jsonb_build_object('earned_points',earned,'points_balance',balance,
   'qualifying_points',qualifying,'badge',badge_name,'public_id',pubid,'recent',recent);
end $$;
grant execute on function public.get_my_reward_summary() to authenticated;

-- Seed the public badge table using the new qualifying rule.
do $$ declare u record; begin
 for u in select id from public.profiles loop
   perform public.fixit_refresh_qualifying_badge(u.id);
 end loop;
end $$;



-- Upgrade opaque public IDs to 64-bit random hexadecimal identifiers.
update public.profiles
set public_id=upper(encode(extensions.gen_random_bytes(8),'hex'));
alter table public.profiles alter column public_id
  set default upper(encode(extensions.gen_random_bytes(8),'hex'));
create or replace function public.assign_fixit_public_id()
returns trigger language plpgsql set search_path=public,extensions as $$
begin
 if new.public_id is null or btrim(new.public_id)='' then
   new.public_id:=upper(encode(extensions.gen_random_bytes(8),'hex'));
 end if;
 return new;
end $$;

create table if not exists public.fixit_user_security_events (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 event_type text not null,
 details jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
alter table public.fixit_user_security_events enable row level security;
revoke all on public.fixit_user_security_events from public,anon,authenticated;
create policy "users read own security events"
on public.fixit_user_security_events for select to authenticated using(user_id=auth.uid());

create or replace function public.set_my_withdrawal_pin(p_pin text,p_confirm_pin text)
returns jsonb language plpgsql security definer set search_path=public,auth,extensions as $$
declare v_email_confirmed timestamptz; v_auth_time bigint; v_had_pin boolean;
begin
 if auth.uid() is null then raise exception 'Sign in first.'; end if;
 if p_pin !~ '^[0-9]{4}$' or p_confirm_pin is distinct from p_pin then
   raise exception 'PIN must contain exactly four matching digits.';
 end if;
 select email_confirmed_at into v_email_confirmed from auth.users where id=auth.uid();
 v_auth_time:=nullif(auth.jwt()->>'auth_time','')::bigint;
 if v_email_confirmed is null then raise exception 'Verify your email before setting a withdrawal PIN.'; end if;
 if v_auth_time is null or to_timestamp(v_auth_time)<now()-interval '10 minutes' then
   raise exception 'For security, sign in again before setting or changing your PIN.';
 end if;
 select exists(select 1 from public.fixit_withdrawal_pins where user_id=auth.uid()) into v_had_pin;
 insert into public.fixit_withdrawal_pins(user_id,pin_hash,failed_attempts,locked_until,updated_at)
 values(auth.uid(),extensions.crypt(p_pin,extensions.gen_salt('bf',12)),0,null,now())
 on conflict(user_id) do update set pin_hash=excluded.pin_hash,failed_attempts=0,locked_until=null,updated_at=now();
 insert into public.fixit_user_security_events(user_id,event_type,details)
 values(auth.uid(),case when v_had_pin then 'withdrawal_pin_reset' else 'withdrawal_pin_created' end,'{}'::jsonb);
 return jsonb_build_object('success',true,'message','Withdrawal PIN saved securely.');
end $$;
revoke all on function public.set_my_withdrawal_pin(text,text) from public,anon;
grant execute on function public.set_my_withdrawal_pin(text,text) to authenticated;


drop policy if exists "admins read user security events" on public.fixit_user_security_events;
create policy "admins read user security events"
on public.fixit_user_security_events for select to authenticated
using(public.is_admin() and coalesce(auth.jwt()->>'aal','aal1')='aal2');

create or replace function public.verify_my_withdrawal_pin(p_pin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare p public.fixit_withdrawal_pins%rowtype; v_locked boolean;
begin
 if auth.uid() is null then raise exception 'Sign in first.'; end if;
 if p_pin !~ '^[0-9]{4}$' then raise exception 'Enter your four-digit PIN.'; end if;
 select * into p from public.fixit_withdrawal_pins where user_id=auth.uid() for update;
 if not found then raise exception 'Set up your withdrawal PIN first.'; end if;
 if p.locked_until is not null and p.locked_until>now() then
   raise exception 'PIN verification is temporarily locked. Try again later.';
 end if;
 if extensions.crypt(p_pin,p.pin_hash)=p.pin_hash then
   update public.fixit_withdrawal_pins set failed_attempts=0,locked_until=null where user_id=auth.uid();
   insert into public.fixit_user_security_events(user_id,event_type,details)
   values(auth.uid(),'withdrawal_pin_verified','{}'::jsonb);
   return jsonb_build_object('success',true,'verified',true);
 end if;
 update public.fixit_withdrawal_pins
   set failed_attempts=case when locked_until is not null and locked_until<=now() then 1 else failed_attempts+1 end,
       locked_until=case when (case when locked_until is not null and locked_until<=now() then 1 else failed_attempts+1 end)>=5 then now()+interval '15 minutes' else null end
   where user_id=auth.uid()
   returning locked_until into p.locked_until;
 insert into public.fixit_user_security_events(user_id,event_type,details)
 values(auth.uid(),'withdrawal_pin_failed',jsonb_build_object('locked',p.locked_until is not null and p.locked_until>now()));
 return jsonb_build_object('success',false,'verified',false,'message','Incorrect PIN.');
end $$;
revoke all on function public.verify_my_withdrawal_pin(text) from public,anon;
grant execute on function public.verify_my_withdrawal_pin(text) to authenticated;


create or replace function public.assign_fixit_public_id()
returns trigger language plpgsql set search_path=public,extensions as $$
begin
 if tg_op='INSERT' then
   new.public_id:=upper(encode(extensions.gen_random_bytes(8),'hex'));
 elsif new.public_id is distinct from old.public_id then
   new.public_id:=old.public_id;
 end if;
 return new;
end $$;
drop trigger if exists profiles_assign_public_id on public.profiles;
create trigger profiles_assign_public_id before insert or update of public_id
on public.profiles for each row execute function public.assign_fixit_public_id();


-- Normalise reversals and upheld-challenge bonuses into their originating reward lots.
-- This keeps the original immutable ledger while ensuring negative reversals offset
-- the original support award and rejected-report challengers retain the full 3 points.
create or replace function public.fixit_user_qualifying_points(p_user_id uuid)
returns bigint language sql stable security definer set search_path=public as $$
  with lots as (
    select l.report_id,
      case
        when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
        when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
        else coalesce(l.details->>'origin_event_type',l.event_type)
      end as origin_event_type,
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) as origin_user_id,
      sum(l.points)::bigint as amount
    from public.community_points_ledger l
    where l.user_id=p_user_id and l.report_id is not null
    group by l.report_id,
      case
        when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
        when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
        else coalesce(l.details->>'origin_event_type',l.event_type)
      end,
      coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
  )
  select greatest(coalesce(sum(case
    when n.status::text in ('verified','verified_qualified') then lots.amount
    when n.status::text='rejected' and lots.origin_event_type='challenge_submitted'
      and exists(select 1 from public.need_votes v
        where v.need_id=n.id and v.user_id=lots.origin_user_id and v.vote::text='challenge')
      then lots.amount
    else 0 end),0)::bigint,0)
  from lots join public.needs n on n.id=lots.report_id
$$;
revoke all on function public.fixit_user_qualifying_points(uuid) from public,anon,authenticated;

create or replace function public.transfer_fixit_points(
 p_recipient_public_id text,p_points integer,p_request_id uuid
) returns jsonb language plpgsql security definer set search_path=public as $$
declare recipient uuid; lot record; remaining integer; take_amount integer; available bigint;
 flags_enabled boolean; sender_verified boolean; transfer_ref uuid:=p_request_id;
 existing public.fixit_points_transfer_requests%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in to transfer points.'; end if;
 if p_request_id is null then raise exception 'A transfer request reference is required.'; end if;
 if p_points is null or p_points<1 or p_points>100000 then raise exception 'Enter a transfer amount between 1 and 100,000 points.'; end if;
 select * into existing from public.fixit_points_transfer_requests where id=p_request_id and sender_id=auth.uid();
 if found then return jsonb_build_object('success',true,'message','This transfer was already processed.','transfer_id',existing.id); end if;
 if exists(select 1 from public.fixit_feature_flags where key='rewards_emergency_stop' and enabled) then raise exception 'Reward transfers are temporarily paused.'; end if;
 select enabled into flags_enabled from public.fixit_feature_flags where key='points_transfers_enabled';
 if coalesce(flags_enabled,false)=false then raise exception 'Points transfers are not currently available.'; end if;
 if not exists(select 1 from public.fixit_feature_flags where key='public_id_enabled' and enabled) then raise exception 'Public FixIt IDs are currently disabled.'; end if;
 select locality_verified into sender_verified from public.profiles where id=auth.uid();
 if not coalesce(sender_verified,false) then raise exception 'Your locality must be verified before transferring points.'; end if;
 select id into recipient from public.profiles where public_id=upper(trim(p_recipient_public_id));
 if recipient is null then raise exception 'That FixIt ID could not be found.'; end if;
 if recipient=auth.uid() then raise exception 'You cannot transfer points to yourself.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(least(auth.uid()::text,recipient::text),0));
 perform pg_advisory_xact_lock(hashtextextended(greatest(auth.uid()::text,recipient::text),0));
 select * into existing from public.fixit_points_transfer_requests where id=p_request_id and sender_id=auth.uid();
 if found then return jsonb_build_object('success',true,'message','This transfer was already processed.','transfer_id',existing.id); end if;
 with lots as (
   select l.report_id,
    case
      when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
      when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
      else coalesce(l.details->>'origin_event_type',l.event_type)
    end origin_event_type,
    coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) origin_user_id,
    sum(l.points)::bigint amount
   from public.community_points_ledger l join public.needs n on n.id=l.report_id
   where l.user_id=auth.uid() and (
     n.status::text in ('verified','verified_qualified') or
     (n.status::text='rejected'
      and case
        when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
        when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
        else coalesce(l.details->>'origin_event_type',l.event_type)
      end='challenge_submitted'
      and exists(select 1 from public.need_votes v where v.need_id=n.id
        and v.user_id=coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) and v.vote::text='challenge')))
   group by l.report_id,
    case
      when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
      when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
      else coalesce(l.details->>'origin_event_type',l.event_type)
    end,
    coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
   having sum(l.points)>0
 ) select coalesce(sum(amount),0) into available from lots;
 if available<p_points then raise exception 'Insufficient qualifying points. Under-review reports and rejected support do not qualify.'; end if;
 insert into public.fixit_points_transfer_requests(id,sender_id,recipient_id,points) values(p_request_id,auth.uid(),recipient,p_points);
 remaining:=p_points;
 for lot in
   select l.report_id,
    case
      when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
      when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
      else coalesce(l.details->>'origin_event_type',l.event_type)
    end origin_event_type,
    coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) origin_user_id,
    sum(l.points)::bigint amount
   from public.community_points_ledger l join public.needs n on n.id=l.report_id
   where l.user_id=auth.uid() and (
     n.status::text in ('verified','verified_qualified') or
     (n.status::text='rejected'
      and case
        when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
        when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
        else coalesce(l.details->>'origin_event_type',l.event_type)
      end='challenge_submitted'
      and exists(select 1 from public.need_votes v where v.need_id=n.id
        and v.user_id=coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) and v.vote::text='challenge')))
   group by l.report_id,
    case
      when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
      when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
      else coalesce(l.details->>'origin_event_type',l.event_type)
    end,
    coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
   having sum(l.points)>0 order by l.report_id,origin_event_type
 loop
   exit when remaining<=0;
   take_amount:=least(remaining::bigint,lot.amount)::integer;
   insert into public.community_points_ledger(user_id,points,event_type,report_id,related_user_id,idempotency_key,details)
   values(auth.uid(),-take_amount,'points_transfer_out',lot.report_id,recipient,
     'transfer-out:'||transfer_ref||':'||lot.report_id||':'||lot.origin_event_type,
     jsonb_build_object('origin_event_type',lot.origin_event_type,'origin_user_id',lot.origin_user_id,'transfer_ref',transfer_ref,'counterparty_public_id',(select public_id from public.profiles where id=recipient)));
   insert into public.community_points_ledger(user_id,points,event_type,report_id,related_user_id,idempotency_key,details)
   values(recipient,take_amount,'points_transfer_in',lot.report_id,auth.uid(),
     'transfer-in:'||transfer_ref||':'||lot.report_id||':'||lot.origin_event_type,
     jsonb_build_object('origin_event_type',lot.origin_event_type,'origin_user_id',lot.origin_user_id,'transfer_ref',transfer_ref,'counterparty_public_id',(select public_id from public.profiles where id=auth.uid())));
   remaining:=remaining-take_amount;
 end loop;
 if remaining<>0 then raise exception 'The qualifying balance changed. No transfer was completed; retry.'; end if;
 return jsonb_build_object('success',true,'message','Qualifying points transferred successfully.','transfer_id',transfer_ref);
end $$;
revoke all on function public.transfer_fixit_points(text,integer,uuid) from public,anon;
grant execute on function public.transfer_fixit_points(text,integer,uuid) to authenticated;


grant select on public.fixit_points_transfer_requests to authenticated;
grant select on public.fixit_user_security_events to authenticated;

create or replace function public.get_my_reward_summary()
returns jsonb language plpgsql stable security definer set search_path=public as $$
declare earned bigint; balance bigint; qualifying bigint; pubid text; recent jsonb; badge_name text;
begin
 if auth.uid() is null then raise exception 'Sign in first.'; end if;
 select coalesce(sum(points) filter(where event_type not in ('points_transfer_in','points_transfer_out')),0)::bigint,
        coalesce(sum(points),0)::bigint
 into earned,balance from public.community_points_ledger where user_id=auth.uid();
 qualifying:=public.fixit_user_qualifying_points(auth.uid());
 select public_id into pubid from public.profiles where id=auth.uid();
 select public.community_badge_for_points(qualifying) into badge_name;
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'points',points,'event_type',event_type,
   'created_at',created_at,'details',details) order by created_at desc),'[]'::jsonb)
 into recent from (select * from public.community_points_ledger
   where user_id=auth.uid() order by created_at desc limit 20) x;
 return jsonb_build_object('earned_points',earned,'points_balance',balance,
   'qualifying_points',qualifying,'badge',badge_name,'public_id',pubid,'recent',recent);
end $$;
revoke all on function public.get_my_reward_summary() from public,anon;
grant execute on function public.get_my_reward_summary() to authenticated;

grant select on public.community_points_ledger to authenticated;


-- Where staff policies include administrators, require AAL2 for the administrator
-- branch while preserving the existing non-admin verifier/moderator staff scope.
do $$
declare p record; q text; w text; roles_sql text;
begin
 for p in
   select schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check
   from pg_policies
   where schemaname in ('public','storage')
     and (coalesce(qual,'') ilike '%is_staff(%' or coalesce(with_check,'') ilike '%is_staff(%')
 loop
   q:=p.qual; w:=p.with_check;
   if q is not null then
     q:=regexp_replace(q,'public\.is_staff\(\)','(public.is_staff() AND (NOT public.is_admin() OR coalesce(auth.jwt()->>''aal'',''aal1'')=''aal2''))','gi');
     q:=regexp_replace(q,'(^|[^.[:alnum:]_])is_staff\(\)','\1(is_staff() AND (NOT public.is_admin() OR coalesce(auth.jwt()->>''aal'',''aal1'')=''aal2''))','gi');
   end if;
   if w is not null then
     w:=regexp_replace(w,'public\.is_staff\(\)','(public.is_staff() AND (NOT public.is_admin() OR coalesce(auth.jwt()->>''aal'',''aal1'')=''aal2''))','gi');
     w:=regexp_replace(w,'(^|[^.[:alnum:]_])is_staff\(\)','\1(is_staff() AND (NOT public.is_admin() OR coalesce(auth.jwt()->>''aal'',''aal1'')=''aal2''))','gi');
   end if;
   select string_agg(case when r='public' then 'public' else quote_ident(r) end,',')
     into roles_sql from unnest(p.roles) r;
   execute format('drop policy %I on %I.%I',p.policyname,p.schemaname,p.tablename);
   execute format('create policy %I on %I.%I as %s for %s to %s%s%s',
     p.policyname,p.schemaname,p.tablename,lower(p.permissive),p.cmd,roles_sql,
     case when q is not null then ' using ('||q||')' else '' end,
     case when w is not null then ' with check ('||w||')' else '' end);
 end loop;
end $$;
