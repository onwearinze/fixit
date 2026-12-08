-- Development release: rewards controls, opaque public IDs, qualifying-point summary and secure internal transfers.
-- This migration is forward-only. Do not apply to production until reviewed and explicitly approved.

create extension if not exists pgcrypto with schema extensions;

alter table public.profiles add column if not exists public_id text;
update public.profiles set public_id = upper(encode(extensions.gen_random_bytes(6),'hex')) where public_id is null;
create unique index if not exists profiles_public_id_uidx on public.profiles(public_id);
alter table public.profiles alter column public_id set default upper(encode(extensions.gen_random_bytes(6),'hex'));

create or replace function public.assign_fixit_public_id()
returns trigger language plpgsql set search_path=public,extensions as $$
begin
 if new.public_id is null or btrim(new.public_id)='' then new.public_id:=upper(encode(extensions.gen_random_bytes(6),'hex')); end if;
 return new;
end $$;
drop trigger if exists profiles_assign_public_id on public.profiles;
create trigger profiles_assign_public_id before insert on public.profiles for each row execute function public.assign_fixit_public_id();

create table if not exists public.fixit_feature_flags(
 key text primary key,
 label text not null,
 description text not null,
 enabled boolean not null default false,
 sensitive boolean not null default false,
 updated_at timestamptz not null default now(),
 updated_by uuid references public.profiles(id) on delete set null
);
alter table public.fixit_feature_flags enable row level security;
drop policy if exists "admins manage fixit feature flags" on public.fixit_feature_flags;
create policy "authenticated read fixit feature flags" on public.fixit_feature_flags for select to authenticated using(true);
drop policy if exists "admins manage fixit feature flags" on public.fixit_feature_flags;
create policy "admins manage fixit feature flags" on public.fixit_feature_flags for all to authenticated
 using(public.is_admin() and coalesce(auth.jwt()->>'aal','aal1')='aal2')
 with check(public.is_admin() and coalesce(auth.jwt()->>'aal','aal1')='aal2');

insert into public.fixit_feature_flags(key,label,description,enabled,sensitive) values
 ('rewards_profile_enabled','Community points on profile','Show earned and qualifying community points.',true,false),
 ('public_id_enabled','Public FixIt ID','Show the private-account-safe public ID for sharing.',true,false),
 ('points_transfers_enabled','Internal points transfers','Allow points to move between FixIt accounts by public ID.',false,true),
 ('withdrawal_pin_enabled','Withdrawal PIN','Require a secure PIN before eligible internal withdrawals when the withdrawal feature is implemented.',false,true),
 ('fix_token_display_enabled','FixIt Token display','Show the future token display with a zero balance and no ticker.',true,false),
 ('fix_conversion_phase1_enabled','Phase 1 points conversion','Allow the approved Phase 1 snapshot and conversion workflow.',false,true),
 ('fix_conversion_phase2_enabled','Phase 2 points conversion','Allow the separately approved Phase 2 conversion workflow.',false,true),
 ('internal_fix_transfers_enabled','Internal FixIt Token transfers','Allow internal ledger transfers of FIX after token launch.',false,true),
 ('wallet_connection_enabled','Connect external wallet','Allow users to connect a compatible Solana wallet.',false,true),
 ('external_fix_withdrawals_enabled','External FIX withdrawals','Allow FIX withdrawals to external Solana wallets.',false,true),
 ('rewards_emergency_stop','Rewards emergency stop','Immediately block all reward transfers, conversions and withdrawals.',true,true)
on conflict(key) do nothing;

create table if not exists public.fixit_admin_audit_log(
 id uuid primary key default gen_random_uuid(), actor_id uuid references public.profiles(id) on delete set null,
 action text not null, target_key text, old_value jsonb, new_value jsonb, created_at timestamptz not null default now()
);
alter table public.fixit_admin_audit_log enable row level security;
drop policy if exists "admins read fixit audit log" on public.fixit_admin_audit_log;
create policy "admins read fixit audit log" on public.fixit_admin_audit_log for select to authenticated using(public.is_admin() and coalesce(auth.jwt()->>'aal','aal1')='aal2');

create or replace function public.set_fixit_feature_flag(p_key text,p_enabled boolean)
returns jsonb language plpgsql security definer set search_path=public,auth as $$
declare old_row public.fixit_feature_flags%rowtype; new_row public.fixit_feature_flags%rowtype;
begin
 if auth.uid() is null or not public.is_admin() or coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then raise exception 'Administrator authenticator verification (AAL2) is required.'; end if;
 if p_key='rewards_emergency_stop' and p_enabled=false then
   if not public.is_admin() then raise exception 'Administrator access required.'; end if;
 end if;
 select * into old_row from public.fixit_feature_flags where key=p_key for update;
 if not found then raise exception 'Unknown feature switch.'; end if;
 if old_row.sensitive and p_enabled and exists(select 1 from public.fixit_feature_flags where key='rewards_emergency_stop' and enabled) and p_key<>'rewards_emergency_stop' then raise exception 'Disable the rewards emergency stop before enabling a sensitive feature.'; end if;
 update public.fixit_feature_flags set enabled=p_enabled,updated_at=now(),updated_by=auth.uid() where key=p_key returning * into new_row;
 insert into public.fixit_admin_audit_log(actor_id,action,target_key,old_value,new_value)
 values(auth.uid(),'feature_flag_changed',p_key,jsonb_build_object('enabled',old_row.enabled),jsonb_build_object('enabled',new_row.enabled));
 return jsonb_build_object('key',new_row.key,'enabled',new_row.enabled,'updated_at',new_row.updated_at);
end $$;
revoke all on function public.set_fixit_feature_flag(text,boolean) from public,anon;
grant execute on function public.set_fixit_feature_flag(text,boolean) to authenticated;

create or replace function public.community_badge_for_points(p_points bigint)
returns text language sql immutable as $$
 select case when coalesce(p_points,0)>=10000000 then 'Community OG'
 when coalesce(p_points,0)>=1000000 then 'Badge 5'
 when coalesce(p_points,0)>=100000 then 'Badge 4'
 when coalesce(p_points,0)>=10000 then 'Badge 3'
 when coalesce(p_points,0)>=1000 then 'Badge 2'
 when coalesce(p_points,0)>=1 then 'Beginner' else 'New Contributor' end
$$;

create or replace function public.get_my_reward_summary()
returns jsonb language plpgsql stable security invoker set search_path=public as $$
declare earned bigint; qualifying bigint; pubid text; recent jsonb;
begin
 select coalesce(sum(points),0)::bigint into earned from public.community_points_ledger where user_id=auth.uid();
 with lots as (
  select l.report_id,
   coalesce(l.details->>'origin_event_type',l.event_type) as origin_event_type,
   coalesce((l.details->>'origin_user_id')::uuid,l.user_id) as origin_user_id,
   sum(l.points)::bigint as amount
  from public.community_points_ledger l
  where l.user_id=auth.uid() and l.report_id is not null
  group by l.report_id,coalesce(l.details->>'origin_event_type',l.event_type),coalesce((l.details->>'origin_user_id')::uuid,l.user_id)
 )
 select coalesce(sum(case
   when n.status in ('verified','verified_qualified') then lots.amount
   when n.status='rejected' and lots.origin_event_type in ('challenge_submitted','challenge_upheld')
        and exists(select 1 from public.need_votes v where v.need_id=n.id and v.user_id=lots.origin_user_id and v.vote='challenge') then lots.amount
   else 0 end),0)::bigint
 into qualifying from lots join public.needs n on n.id=lots.report_id;
 select public_id into pubid from public.profiles where id=auth.uid();
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'points',points,'event_type',event_type,'created_at',created_at,'details',details) order by created_at desc),'[]'::jsonb)
 into recent from (select * from public.community_points_ledger where user_id=auth.uid() order by created_at desc limit 10) x;
 return jsonb_build_object('earned_points',earned,'qualifying_points',qualifying,'badge',public.community_badge_for_points(qualifying),'public_id',pubid,'recent',recent);
end $$;
grant execute on function public.get_my_reward_summary() to authenticated;

create or replace function public.transfer_fixit_points(p_recipient_public_id text,p_points integer)
returns jsonb language plpgsql security definer set search_path=public as $$
declare recipient uuid; lot record; remaining integer; take_amount integer; available bigint; flags_enabled boolean; sender_verified boolean; transfer_ref uuid:=gen_random_uuid();
begin
 if auth.uid() is null then raise exception 'Sign in to transfer points.'; end if;
 if p_points is null or p_points<1 or p_points>100000 then raise exception 'Enter a transfer amount between 1 and 100,000 points.'; end if;
 if exists(select 1 from public.fixit_feature_flags where key='rewards_emergency_stop' and enabled) then raise exception 'Reward transfers are temporarily paused.'; end if;
 select enabled into flags_enabled from public.fixit_feature_flags where key='points_transfers_enabled';
 if coalesce(flags_enabled,false)=false then raise exception 'Points transfers are not currently available.'; end if;
 select locality_verified into sender_verified from public.profiles where id=auth.uid();
 if not coalesce(sender_verified,false) then raise exception 'Your locality must be verified before transferring points.'; end if;
 select id into recipient from public.profiles where public_id=upper(trim(p_recipient_public_id));
 if recipient is null then raise exception 'That FixIt ID could not be found.'; end if;
 if recipient=auth.uid() then raise exception 'You cannot transfer points to yourself.'; end if;
 perform pg_advisory_xact_lock(hashtext(auth.uid()::text));
 with lots as (
  select l.report_id,coalesce(l.details->>'origin_event_type',l.event_type) origin_event_type,
   coalesce((l.details->>'origin_user_id')::uuid,l.user_id) origin_user_id,sum(l.points)::bigint amount
  from public.community_points_ledger l join public.needs n on n.id=l.report_id
  where l.user_id=auth.uid() and l.report_id is not null
    and (n.status in ('verified','verified_qualified') or (n.status='rejected' and coalesce(l.details->>'origin_event_type',l.event_type) in ('challenge_submitted','challenge_upheld') and exists(select 1 from public.need_votes v where v.need_id=n.id and v.user_id=coalesce((l.details->>'origin_user_id')::uuid,l.user_id) and v.vote='challenge')))
  group by l.report_id,coalesce(l.details->>'origin_event_type',l.event_type),coalesce((l.details->>'origin_user_id')::uuid,l.user_id)
 ) select coalesce(sum(amount),0) into available from lots;
 if available<p_points then raise exception 'Insufficient qualifying points. Points from reports under review or rejected support are not transferable.'; end if;
 remaining:=p_points;
 for lot in
  select l.report_id,coalesce(l.details->>'origin_event_type',l.event_type) origin_event_type,
   coalesce((l.details->>'origin_user_id')::uuid,l.user_id) origin_user_id,sum(l.points)::bigint amount
  from public.community_points_ledger l join public.needs n on n.id=l.report_id
  where l.user_id=auth.uid() and l.report_id is not null and (
   n.status in ('verified','verified_qualified') or
   (n.status='rejected' and coalesce(l.details->>'origin_event_type',l.event_type) in ('challenge_submitted','challenge_upheld') and exists(select 1 from public.need_votes v where v.need_id=n.id and v.user_id=coalesce((l.details->>'origin_user_id')::uuid,l.user_id) and v.vote='challenge')))
  group by l.report_id,coalesce(l.details->>'origin_event_type',l.event_type),coalesce((l.details->>'origin_user_id')::uuid,l.user_id)
  having sum(l.points)>0 order by l.report_id,origin_event_type
 loop
  exit when remaining<=0;
  take_amount:=least(remaining,lot.amount::integer);
  insert into public.community_points_ledger(user_id,points,event_type,report_id,related_user_id,idempotency_key,details)
  values(auth.uid(),-take_amount,'points_transfer_out',lot.report_id,recipient,'transfer-out:'||transfer_ref||':'||lot.report_id||':'||lot.origin_event_type,jsonb_build_object('origin_event_type',lot.origin_event_type,'origin_user_id',lot.origin_user_id,'transfer_ref',transfer_ref));
  insert into public.community_points_ledger(user_id,points,event_type,report_id,related_user_id,idempotency_key,details)
  values(recipient,take_amount,'points_transfer_in',lot.report_id,auth.uid(),'transfer-in:'||transfer_ref||':'||lot.report_id||':'||lot.origin_event_type,jsonb_build_object('origin_event_type',lot.origin_event_type,'origin_user_id',lot.origin_user_id,'transfer_ref',transfer_ref,'sender_public_id',(select public_id from public.profiles where id=auth.uid())));
  remaining:=remaining-take_amount;
 end loop;
 if remaining<>0 then raise exception 'The qualifying balance changed during transfer. Please retry.'; end if;
 return jsonb_build_object('success',true,'message','Qualifying points transferred successfully.');
end $$;

revoke all on function public.transfer_fixit_points(text,integer) from public,anon;
grant execute on function public.transfer_fixit_points(text,integer) to authenticated;

-- Direct table writes are not allowed for feature flags or audit events.
revoke all on public.fixit_feature_flags from anon,authenticated;
grant select on public.fixit_feature_flags to authenticated;
revoke all on public.fixit_admin_audit_log from anon,authenticated;
grant select on public.fixit_admin_audit_log to authenticated;
