-- FixIt 9ja referral rewards: anonymous codes, one-time qualification, permanent ledger awards.
-- Referred-account deletion or later locality changes do not reverse a qualified reward.

create table if not exists public.fixit_referral_codes (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  referral_code text not null unique,
  created_at timestamptz not null default now(),
  constraint fixit_referral_code_format check (referral_code ~ '^FX9-[A-Z0-9]{12}$')
);

create table if not exists public.fixit_referrals (
  id uuid primary key default gen_random_uuid(),
  referrer_id uuid not null references public.profiles(id) on delete cascade,
  referred_user_id uuid references public.profiles(id) on delete set null,
  referral_code text not null,
  status text not null default 'pending' check (status in ('pending','qualified','revoked')),
  points_awarded integer not null default 0 check (points_awarded in (0,3)),
  created_at timestamptz not null default now(),
  qualified_at timestamptz,
  revoked_at timestamptz,
  revoked_by uuid references public.profiles(id) on delete set null,
  revocation_reason text,
  unique (referred_user_id),
  constraint fixit_referral_not_self check (referred_user_id is null or referred_user_id <> referrer_id)
);
create index if not exists fixit_referrals_referrer_status_idx on public.fixit_referrals(referrer_id,status,created_at desc);
create index if not exists fixit_referrals_referred_idx on public.fixit_referrals(referred_user_id);
alter table public.fixit_referral_codes enable row level security;
alter table public.fixit_referrals enable row level security;
revoke all on public.fixit_referral_codes from public,anon,authenticated;
revoke all on public.fixit_referrals from public,anon,authenticated;

create or replace function public.fixit_generate_referral_code()
returns text language plpgsql volatile security definer set search_path=public as $$
declare v_code text;
begin
  loop
    v_code := 'FX9-' || upper(substr(encode(gen_random_bytes(6),'hex'),1,12));
    exit when not exists(select 1 from public.fixit_referral_codes where referral_code=v_code);
  end loop;
  return v_code;
end $$;
revoke all on function public.fixit_generate_referral_code() from public,anon,authenticated;

create or replace function public.fixit_ensure_referral_code(p_user_id uuid)
returns text language plpgsql security definer set search_path=public as $$
declare v_code text;
begin
  select referral_code into v_code from public.fixit_referral_codes where user_id=p_user_id;
  if v_code is null then
    insert into public.fixit_referral_codes(user_id,referral_code)
    values(p_user_id,public.fixit_generate_referral_code())
    on conflict(user_id) do nothing;
    select referral_code into v_code from public.fixit_referral_codes where user_id=p_user_id;
  end if;
  return v_code;
end $$;
revoke all on function public.fixit_ensure_referral_code(uuid) from public,anon,authenticated;

create or replace function public.fixit_validate_referral_code(p_code text)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.fixit_referral_codes where referral_code=upper(trim(coalesce(p_code,''))))
$$;
revoke all on function public.fixit_validate_referral_code(text) from public;
grant execute on function public.fixit_validate_referral_code(text) to anon,authenticated;

-- Signup trigger records the referral against the new account, without exposing referrer identity.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public as $$
declare
  v_gender text;
  v_display_name text;
  v_code text;
  v_referrer uuid;
begin
  v_gender := case when NEW.raw_user_meta_data->>'gender' in ('male','female','prefer_not_to_say') then NEW.raw_user_meta_data->>'gender' else null end;
  v_display_name := coalesce(nullif(trim(NEW.raw_user_meta_data->>'display_name'),''),nullif(trim(NEW.raw_user_meta_data->>'full_name'),''),nullif(trim(NEW.raw_user_meta_data->>'name'),''),nullif(trim(split_part(coalesce(NEW.email,''),'@',1)),''),'FixIt member');
  insert into public.profiles(id,display_name,state,lga,community)
  values(NEW.id,v_display_name,coalesce(NEW.raw_user_meta_data->>'state',''),coalesce(NEW.raw_user_meta_data->>'lga',''),coalesce(NEW.raw_user_meta_data->>'community',''));
  insert into public.profile_demographics(user_id,gender) values(NEW.id,v_gender) on conflict(user_id) do nothing;
  v_code := upper(trim(coalesce(NEW.raw_user_meta_data->>'referral_code','')));
  if v_code <> '' then
    select user_id into v_referrer from public.fixit_referral_codes where referral_code=v_code;
    if v_referrer is not null and v_referrer <> NEW.id then
      insert into public.fixit_referrals(referrer_id,referred_user_id,referral_code)
      values(v_referrer,NEW.id,v_code) on conflict(referred_user_id) do nothing;
    end if;
  end if;
  return NEW;
end $$;

-- OAuth signups cannot pass Supabase user metadata before provider redirect. This one-time
-- RPC permits applying a pending browser code only shortly after account creation.
create or replace function public.claim_my_referral_code(p_code text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_referrer uuid; v_created timestamptz;
begin
  if auth.uid() is null then raise exception 'Sign in to apply a referral code.'; end if;
  if exists(select 1 from public.fixit_referrals where referred_user_id=auth.uid()) then
    return jsonb_build_object('success',true,'already_applied',true);
  end if;
  select created_at into v_created from public.profiles where id=auth.uid();
  if v_created is null or v_created < now()-interval '30 minutes' then
    raise exception 'Referral codes can only be applied during new account registration.';
  end if;
  select user_id into v_referrer from public.fixit_referral_codes where referral_code=upper(trim(coalesce(p_code,'')));
  if v_referrer is null then raise exception 'That referral code is not valid.'; end if;
  if v_referrer=auth.uid() then raise exception 'You cannot refer yourself.'; end if;
  insert into public.fixit_referrals(referrer_id,referred_user_id,referral_code)
  values(v_referrer,auth.uid(),upper(trim(p_code))) on conflict(referred_user_id) do nothing;
  return jsonb_build_object('success',true,'applied',true);
end $$;
revoke all on function public.claim_my_referral_code(text) from public,anon;
grant execute on function public.claim_my_referral_code(text) to authenticated;

create or replace function public.fixit_qualify_referral()
returns trigger language plpgsql security definer set search_path=public as $$
declare r public.fixit_referrals%rowtype;
begin
  if NEW.locality_verified is true and NEW.locality_verification_level in ('lga','community')
     and (TG_OP='INSERT' or OLD.locality_verified is distinct from NEW.locality_verified or OLD.locality_verification_level is distinct from NEW.locality_verification_level) then
    select * into r from public.fixit_referrals where referred_user_id=NEW.id and status='pending' for update;
    if found then
      update public.fixit_referrals set status='qualified',points_awarded=3,qualified_at=now() where id=r.id;
      insert into public.community_points_ledger(user_id,points,event_type,related_user_id,idempotency_key,details)
      values(r.referrer_id,3,'referral_qualified',NEW.id,'referral-qualified:'||r.id::text,
        jsonb_build_object('referral_id',r.id,'referral_code',r.referral_code,'qualification_level',NEW.locality_verification_level,'permanent',true))
      on conflict(idempotency_key) do nothing;
      insert into public.community_notifications(user_id,kind,title,message)
      values(r.referrer_id,'referral_qualified','Referral qualified','A friend you invited has completed locality verification. 3 qualified reward points have been added to your account.');
    end if;
  end if;
  return NEW;
end $$;
revoke all on function public.fixit_qualify_referral() from public,anon,authenticated;
drop trigger if exists fixit_qualify_referral_on_locality on public.profiles;
create trigger fixit_qualify_referral_on_locality after update of locality_verified,locality_verification_level on public.profiles
for each row execute function public.fixit_qualify_referral();

create or replace function public.get_my_referral_summary()
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_code text; v_total integer; v_qualified integer; v_pending integer; v_lost integer;
begin
  if auth.uid() is null then raise exception 'Sign in to view your referrals.'; end if;
  v_code := public.fixit_ensure_referral_code(auth.uid());
  select count(*)::integer,
    count(*) filter(where status='qualified')::integer,
    count(*) filter(where status='pending')::integer,
    count(*) filter(where status='revoked')::integer
  into v_total,v_qualified,v_pending,v_lost
  from public.fixit_referrals where referrer_id=auth.uid();
  return jsonb_build_object('referral_code',v_code,'total_referred',v_total,'qualified',v_qualified,'pending',v_pending,'lost',v_lost,'qualified_points',v_qualified*3);
end $$;
revoke all on function public.get_my_referral_summary() from public,anon;
grant execute on function public.get_my_referral_summary() to authenticated;

-- Only an AAL2 administrator can revoke an awarded referral, with a required reason and audit trail.
create or replace function public.admin_revoke_referral(p_referral_id uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path=public,auth as $$
declare r public.fixit_referrals%rowtype;
begin
  if auth.uid() is null or not public.is_admin() or coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then
    raise exception 'Administrator authenticator verification (AAL2) is required.';
  end if;
  if length(trim(coalesce(p_reason,''))) not between 20 and 500 then raise exception 'Provide a specific revocation reason of 20 to 500 characters.'; end if;
  select * into r from public.fixit_referrals where id=p_referral_id for update;
  if not found then raise exception 'Referral record not found.'; end if;
  if r.status<>'qualified' or r.points_awarded<>3 then raise exception 'Only an active qualified referral reward can be revoked.'; end if;
  update public.fixit_referrals set status='revoked',points_awarded=0,revoked_at=now(),revoked_by=auth.uid(),revocation_reason=trim(p_reason) where id=r.id;
  insert into public.community_points_ledger(user_id,points,event_type,related_user_id,idempotency_key,details)
  values(r.referrer_id,-3,'referral_revoked',r.referred_user_id,'referral-revoked:'||r.id::text,
    jsonb_build_object('referral_id',r.id,'reason',trim(p_reason),'revoked_by',auth.uid()))
  on conflict(idempotency_key) do nothing;
  insert into public.fixit_admin_audit_log(actor_id,action,target_key,old_value,new_value)
  values(auth.uid(),'referral_reward_revoked',r.id::text,jsonb_build_object('status','qualified','points',3),jsonb_build_object('status','revoked','points',0,'reason',trim(p_reason)));
  insert into public.community_notifications(user_id,kind,title,message)
  values(r.referrer_id,'referral_revoked','Referral reward revoked','An administrator has revoked a referral reward following a fraud review. Contact FixIt support if you believe this was an error.');
  return jsonb_build_object('success',true,'message','Referral reward revoked and recorded in the audit log.');
end $$;
revoke all on function public.admin_revoke_referral(uuid,text) from public,anon,authenticated;
grant execute on function public.admin_revoke_referral(uuid,text) to authenticated;

-- Reward summary distinguishes activity earnings, qualifying points, transfers received and current balance.
create or replace function public.get_my_reward_summary()
returns jsonb language plpgsql stable security invoker set search_path=public as $$
declare v_earned bigint; v_qualifying bigint; v_transfers bigint; v_balance bigint; v_pubid text; v_recent jsonb;
begin
  select coalesce(sum(points) filter(where event_type not in ('points_transfer_in','points_transfer_out')),0)::bigint,
         coalesce(sum(points) filter(where event_type='points_transfer_in'),0)::bigint,
         coalesce(sum(points),0)::bigint
    into v_earned,v_transfers,v_balance
  from public.community_points_ledger where user_id=auth.uid();
  with lots as (
    select l.report_id,coalesce(l.details->>'origin_event_type',l.event_type) origin_event_type,
      coalesce((l.details->>'origin_user_id')::uuid,l.user_id) origin_user_id,sum(l.points)::bigint amount
    from public.community_points_ledger l where l.user_id=auth.uid() and l.report_id is not null
    group by l.report_id,coalesce(l.details->>'origin_event_type',l.event_type),coalesce((l.details->>'origin_user_id')::uuid,l.user_id)
  ), report_qualifying as (
    select coalesce(sum(case when n.status in ('verified','verified_qualified') then lots.amount
      when n.status='rejected' and lots.origin_event_type in ('challenge_submitted','challenge_upheld')
       and exists(select 1 from public.need_votes v where v.need_id=n.id and v.user_id=lots.origin_user_id and v.vote='challenge') then lots.amount else 0 end),0)::bigint amount
    from lots join public.needs n on n.id=lots.report_id
  ), referral_qualifying as (
    select coalesce(sum(points),0)::bigint amount from public.community_points_ledger
    where user_id=auth.uid() and event_type in ('referral_qualified','referral_revoked')
  )
  select report_qualifying.amount + referral_qualifying.amount into v_qualifying from report_qualifying,referral_qualifying;
  select public_id into v_pubid from public.profiles where id=auth.uid();
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'points',points,'event_type',event_type,'created_at',created_at,'details',details) order by created_at desc),'[]'::jsonb)
  into v_recent from (select * from public.community_points_ledger where user_id=auth.uid() order by created_at desc limit 12) x;
  return jsonb_build_object('earned_points',v_earned,'qualifying_points',v_qualifying,'transferred_points',v_transfers,'points_balance',v_balance,
    'badge',public.community_badge_for_points(v_qualifying),'public_id',v_pubid,'recent',v_recent);
end $$;
grant execute on function public.get_my_reward_summary() to authenticated;

create or replace function public.admin_list_referrals(p_limit integer default 100)
returns jsonb language plpgsql stable security definer set search_path=public,auth as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_admin() or coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then
    raise exception 'Administrator authenticator verification (AAL2) is required.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'status',r.status,'points_awarded',r.points_awarded,'referral_code',r.referral_code,
    'created_at',r.created_at,'qualified_at',r.qualified_at,'revoked_at',r.revoked_at,'revocation_reason',r.revocation_reason,
    'referrer_name',coalesce(a.display_name,'Deleted account'),'referred_name',coalesce(b.display_name,'Deleted account')
  ) order by r.created_at desc),'[]'::jsonb)
  into v_rows from (
    select * from public.fixit_referrals order by created_at desc limit greatest(1,least(coalesce(p_limit,100),250))
  ) r left join public.profiles a on a.id=r.referrer_id left join public.profiles b on b.id=r.referred_user_id;
  return v_rows;
end $$;
revoke all on function public.admin_list_referrals(integer) from public,anon,authenticated;
grant execute on function public.admin_list_referrals(integer) to authenticated;
