-- FixIt 9ja: participation, reward unlocks, video guides, push audiences and event queue.

-- Admin-configurable public video library (Vimeo embeds only).
create table if not exists public.fixit_video_guides (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 2 and 120),
  description text check (description is null or length(description) <= 500),
  embed_url text not null check (embed_url ~ '^https://(player\.)?vimeo\.com/video/[0-9]+([?].*)?$'),
  sort_order integer not null default 0,
  is_published boolean not null default true,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.fixit_video_guides enable row level security;
revoke all on public.fixit_video_guides from anon, authenticated;
grant select on public.fixit_video_guides to anon, authenticated;
grant insert, update, delete on public.fixit_video_guides to authenticated;
create policy fixit_video_guides_public_published on public.fixit_video_guides for select to anon, authenticated using (is_published or public.is_admin());
create policy fixit_video_guides_admin_write on public.fixit_video_guides for all to authenticated using (public.is_admin() and coalesce(auth.jwt()->>'aal','aal1')='aal2') with check (public.is_admin() and coalesce(auth.jwt()->>'aal','aal1')='aal2');

create table if not exists public.fixit_video_settings (
  id integer primary key check (id=1),
  layout text not null default 'grid' check (layout in ('grid','featured','list')),
  columns integer not null default 2 check (columns between 1 and 3),
  tile_size text not null default 'medium' check (tile_size in ('small','medium','large')),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);
alter table public.fixit_video_settings enable row level security;
revoke all on public.fixit_video_settings from anon, authenticated;
grant select on public.fixit_video_settings to anon, authenticated;
grant insert, update on public.fixit_video_settings to authenticated;
create policy fixit_video_settings_public_read on public.fixit_video_settings for select to anon, authenticated using (true);
create policy fixit_video_settings_admin_write on public.fixit_video_settings for all to authenticated using (public.is_admin() and coalesce(auth.jwt()->>'aal','aal1')='aal2') with check (public.is_admin() and coalesce(auth.jwt()->>'aal','aal1')='aal2');
insert into public.fixit_video_settings(id) values(1) on conflict(id) do nothing;

-- Admin push campaigns may target a verification-status subset within their geographic audience.
alter table public.push_notification_campaigns add column if not exists verification_filter text not null default 'any';
alter table public.push_notification_campaigns drop constraint if exists push_notification_campaigns_verification_filter_check;
alter table public.push_notification_campaigns add constraint push_notification_campaigns_verification_filter_check check (verification_filter in ('any','verified','non_verified'));

-- Report type distinguishes a report inside the author's verified locality from one outside it.
alter table public.needs add column if not exists report_mode text not null default 'verified_locality';
alter table public.needs drop constraint if exists needs_locality_scope_check;
alter table public.needs add constraint needs_locality_scope_check check (locality_scope in ('community','lga','state'));
alter table public.needs drop constraint if exists needs_report_mode_check;
alter table public.needs add constraint needs_report_mode_check check (report_mode in ('verified_locality','outside_verified_locality'));
alter table public.need_votes add column if not exists support_weight integer not null default 1 check (support_weight between 1 and 3);

create or replace function public.validate_need_geography()
returns trigger language plpgsql set search_path to '' as $function$
declare prof public.profiles%rowtype; expected_scope text;
begin
  if not exists(select 1 from public.nigeria_lga_boundaries b where lower(trim(b.state_name))=lower(trim(new.state)) and lower(trim(b.lga_name))=lower(trim(new.lga))) then
    raise exception 'Select an LGA that belongs to the selected state.';
  end if;
  if nullif(trim(coalesce(new.community,'')),'') is not null and not exists(
    select 1 from public.nigeria_ward_boundaries w where lower(trim(w.state))=lower(trim(new.state)) and lower(trim(w.lga))=lower(trim(new.lga)) and lower(trim(w.ward))=lower(trim(new.community))
  ) then raise exception 'Select a ward/community that belongs to the selected LGA.'; end if;
  new.community:=nullif(trim(coalesce(new.community,'')),'');
  if tg_op='INSERT' and auth.uid() is not null then
    select * into prof from public.profiles where id=auth.uid();
    if not found or not prof.locality_verified then raise exception 'Locality verification is required before reporting a community need.'; end if;
    if lower(trim(prof.state))<>lower(trim(new.state)) then raise exception 'You can only report needs within your verified state.'; end if;
    if new.report_mode='outside_verified_locality' then
      if new.community is null then raise exception 'Select the exact community for an outside-locality report.'; end if;
      expected_scope:=case when lower(trim(prof.lga))=lower(trim(new.lga)) then 'lga' else 'state' end;
      if new.locality_scope<>expected_scope then raise exception 'Outside-locality participation must be '||upper(expected_scope)||'-wide.'; end if;
      if prof.locality_verification_level='community' and lower(trim(prof.lga))=lower(trim(new.lga)) and lower(trim(prof.community))=lower(trim(new.community)) then
        raise exception 'This is within your verified community. Select the verified-locality report option.';
      end if;
    else
      if new.locality_scope='state' then raise exception 'State-wide participation is reserved for reports outside your verified locality.'; end if;
      if lower(trim(prof.lga))<>lower(trim(new.lga)) then raise exception 'For a report outside your verified LGA, select outside verified locality.'; end if;
      if prof.locality_verification_level='lga' and new.locality_scope='community' then
        raise exception 'LGA-verified members must use LGA-wide participation for reports in their LGA.';
      end if;
      if prof.locality_verification_level='community' and new.locality_scope='community' and lower(trim(prof.community))<>lower(trim(coalesce(new.community,''))) then
        raise exception 'A community-scoped report must be within your verified community. Use an outside-locality report for another community.';
      end if;
    end if;
  end if;
  return new;
end;
$function$;

-- One server-side check per member per Nigeria-local calendar day, across all devices.
create table if not exists public.fixit_lga_daily_rechecks (user_id uuid not null references auth.users(id) on delete cascade, local_date date not null, created_at timestamptz not null default now(), primary key(user_id,local_date));
alter table public.fixit_lga_daily_rechecks enable row level security;
revoke all on public.fixit_lga_daily_rechecks from anon,authenticated;

-- Dedicated daily GPS recheck: only upgrades an LGA-verified profile when a fresh, accurate fix matches its declared ward.
create or replace function public.recheck_lga_community_verification(
  p_latitude double precision, p_longitude double precision, p_accuracy_m double precision, p_location_captured_at timestamptz
) returns jsonb language plpgsql security definer set search_path to 'public','extensions' as $function$
declare prof public.profiles%rowtype; ward public.nigeria_ward_boundaries%rowtype; point_geom geometry; v_day date; v_claimed integer;
begin
  if auth.uid() is null then raise exception 'Sign in required.'; end if;
  select * into prof from public.profiles where id=auth.uid() for update;
  if not found or not prof.locality_verified or prof.locality_verification_level<>'lga' then
    return jsonb_build_object('success',true,'upgraded',false,'reason','not_lga_verified');
  end if;
  v_day:=(now() at time zone 'Africa/Lagos')::date;
  insert into public.fixit_lga_daily_rechecks(user_id,local_date) values(auth.uid(),v_day) on conflict do nothing;
  get diagnostics v_claimed=row_count;
  if v_claimed=0 then return jsonb_build_object('success',true,'upgraded',false,'reason','already_checked_today'); end if;
  if p_latitude is null or p_longitude is null or p_accuracy_m is null or p_accuracy_m<=0 or p_accuracy_m>100
     or p_location_captured_at is null or p_location_captured_at<now()-interval '5 minutes' or p_location_captured_at>now()+interval '1 minute' then
    return jsonb_build_object('success',true,'upgraded',false,'reason','gps_not_accurate_or_fresh');
  end if;
  point_geom:=st_setsrid(st_makepoint(p_longitude,p_latitude),4326);
  select * into ward from public.nigeria_ward_boundaries w where w.boundary is not null and st_covers(w.boundary,point_geom) limit 1;
  if not found or lower(trim(prof.state))<>lower(trim(ward.state)) or lower(trim(prof.lga))<>lower(trim(ward.lga)) or lower(trim(prof.community))<>lower(trim(ward.ward)) then
    return jsonb_build_object('success',true,'upgraded',false,'reason','outside_declared_community');
  end if;
  update public.profiles set locality_verification_level='community',locality_verified=true,updated_at=now() where id=auth.uid();
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,details)
  values(auth.uid(),'locality_lga_upgraded_to_community','profile',auth.uid(),jsonb_build_object('method','daily_gps_recheck','accuracy_m',p_accuracy_m,'ward_objectid',ward.objectid));
  return jsonb_build_object('success',true,'upgraded',true,'verification_level','community');
end;
$function$;
revoke all on function public.recheck_lga_community_verification(double precision,double precision,double precision,timestamptz) from public,anon;
grant execute on function public.recheck_lga_community_verification(double precision,double precision,double precision,timestamptz) to authenticated;

-- Qualifying points remain recorded but are locked until locality verification.
create or replace function public.get_my_reward_summary()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare v_earned bigint; v_qualifying bigint; v_transfers bigint; v_balance bigint; v_pubid text; v_recent jsonb; v_verified boolean;
begin
 if auth.uid() is null then raise exception 'Sign in to view your rewards.'; end if;
 select locality_verified into v_verified from public.profiles where id=auth.uid();
 select coalesce(sum(points) filter(where event_type not in ('points_transfer_in','points_transfer_out')),0)::bigint,
        coalesce(sum(points) filter(where event_type='points_transfer_in'),0)::bigint,
        coalesce(sum(points),0)::bigint
 into v_earned,v_transfers,v_balance from public.community_points_ledger where user_id=auth.uid();
 v_qualifying:=public.fixit_user_qualifying_points(auth.uid());
 select public_id into v_pubid from public.profiles where id=auth.uid();
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'points',points,'event_type',event_type,'created_at',created_at,'details',details) order by created_at desc),'[]'::jsonb)
 into v_recent from (select * from public.community_points_ledger where user_id=auth.uid() order by created_at desc limit 12) x;
 return jsonb_build_object('earned_points',v_earned,'qualifying_points',v_qualifying,
  'unlocked_qualifying_points',case when coalesce(v_verified,false) then v_qualifying else 0 end,
  'locked_qualifying_points',case when coalesce(v_verified,false) then 0 else v_qualifying end,
  'locality_verified',coalesce(v_verified,false),'token_conversion_eligible',coalesce(v_verified,false),
  'transferred_points',v_transfers,'points_balance',v_balance,'badge',public.community_badge_for_points(v_qualifying),'public_id',v_pubid,'recent',v_recent);
end;
$function$;
revoke all on function public.get_my_reward_summary() from public,anon;
grant execute on function public.get_my_reward_summary() to authenticated;

-- Private event queue for automatic web-push notifications.
create table if not exists public.fixit_push_event_queue (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 title text not null check(length(title) between 1 and 80), message text not null check(length(message) between 1 and 240),
 target_url text not null default 'https://fixit9ja.org/', event_key text not null unique,
 status text not null default 'pending' check(status in ('pending','delivered','failed','expired')),
 attempts integer not null default 0, last_error text, created_at timestamptz not null default now(), processed_at timestamptz
);
alter table public.fixit_push_event_queue enable row level security;
revoke all on public.fixit_push_event_queue from anon,authenticated;
grant all on public.fixit_push_event_queue to service_role;

create or replace function public.enqueue_fixit_push_event(p_user_id uuid,p_title text,p_message text,p_event_key text,p_url text default 'https://fixit9ja.org/')
returns void language plpgsql security definer set search_path to 'public' as $function$
begin
 if p_user_id is null or p_title is null or p_message is null or p_event_key is null then return; end if;
 insert into public.fixit_push_event_queue(user_id,title,message,target_url,event_key)
 values(p_user_id,left(p_title,80),left(p_message,240),coalesce(p_url,'https://fixit9ja.org/'),p_event_key)
 on conflict(event_key) do nothing;
end;
$function$;
revoke all on function public.enqueue_fixit_push_event(uuid,text,text,text,text) from public,anon,authenticated;

create or replace function public.fixit_queue_locality_push()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
 if old.status is distinct from new.status and new.status in ('approved','rejected') then
  perform public.enqueue_fixit_push_event(new.user_id,'Locality verification '||case when new.status='approved' then 'approved' else 'rejected' end,
   case when new.status='approved' then 'Your FixIt locality verification has been approved. You can now participate in eligible community activities.' else 'Your FixIt locality verification request was not approved. Review the note in your profile and try again when ready.' end,
   'locality-decision:'||new.id||':'||new.status);
 end if;
 return new;
end;
$function$;
drop trigger if exists fixit_queue_locality_push on public.locality_verification_requests;
create trigger fixit_queue_locality_push after update of status on public.locality_verification_requests for each row execute function public.fixit_queue_locality_push();

create or replace function public.fixit_queue_points_transfer_push()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
 if new.event_type='points_transfer_in' then
  perform public.enqueue_fixit_push_event(new.user_id,'You received FixIt points',abs(new.points)::text||' points have been received from another FixIt member.','points-in:'||new.id);
 elsif new.event_type='points_transfer_out' then
  perform public.enqueue_fixit_push_event(new.user_id,'Points transfer sent',abs(new.points)::text||' points were successfully sent to another FixIt member.','points-out:'||new.id);
 end if;
 return new;
end;
$function$;
drop trigger if exists fixit_queue_points_transfer_push on public.community_points_ledger;
create trigger fixit_queue_points_transfer_push after insert on public.community_points_ledger for each row execute function public.fixit_queue_points_transfer_push();

create or replace function public.fixit_queue_referral_push()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
 if tg_op='INSERT' then
  perform public.enqueue_fixit_push_event(new.referrer_id,'You received a referral','Someone joined FixIt using your referral. Their reward will qualify when they complete locality verification.','referral-created:'||new.id);
 elsif old.status is distinct from new.status and new.status='qualified' then
  perform public.enqueue_fixit_push_event(new.referrer_id,'Your referral is verified','Your referred member has completed locality verification. Your 3 referral points have qualified.','referral-qualified:'||new.id);
 end if;
 return new;
end;
$function$;
drop trigger if exists fixit_queue_referral_push on public.fixit_referrals;
create trigger fixit_queue_referral_push after insert or update of status on public.fixit_referrals for each row execute function public.fixit_queue_referral_push();

create or replace function public.record_failed_points_transfer_notification(p_reason text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_uid uuid:=auth.uid(); v_count integer;
begin
 if v_uid is null then raise exception 'Sign in required.'; end if;
 select count(*) into v_count from public.fixit_push_event_queue where user_id=v_uid and event_key like 'points-failed:%' and created_at>now()-interval '5 minutes';
 if v_count>=1 then return jsonb_build_object('success',true,'rate_limited',true); end if;
 perform public.enqueue_fixit_push_event(v_uid,'Points transfer unsuccessful',left(coalesce(nullif(trim(p_reason),''),'Your points transfer could not be completed. No points were moved.'),240),'points-failed:'||v_uid||':'||clock_timestamp()::text);
 return jsonb_build_object('success',true,'queued',true);
end;
$function$;
revoke all on function public.record_failed_points_transfer_notification(text) from public,anon;
grant execute on function public.record_failed_points_transfer_notification(text) to authenticated;

-- Run the queue worker every minute using the existing private cron token and project URL vault secrets.
select cron.unschedule(jobid) from cron.job where jobname='fixit-push-event-worker';
select cron.schedule('fixit-push-event-worker','* * * * *', $$
 select net.http_post(
  url:=(select decrypted_secret from vault.decrypted_secrets where name='project_url')||'/functions/v1/process-push-events',
  headers:=jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||(select decrypted_secret from vault.decrypted_secrets where name='fixit_engagement_cron_token')),
  body:='{}'::jsonb
 );
$$);

-- Participation rules for the two report modes, with stronger support weight from
-- residents community-verified in the exact affected community on outside-locality reports.
create or replace function public.cast_need_vote(p_need_id uuid,p_vote_type public.vote_type,p_reason text default null,p_challenger_public boolean default false)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare prof public.profiles%rowtype; n public.needs%rowtype; previous_vote public.vote_type; first_action boolean; v_weight integer:=1;
begin
 if auth.uid() is null then raise exception 'Sign in to vote.'; end if;
 select * into prof from public.profiles where id=auth.uid();
 if not found or not prof.locality_verified then raise exception 'Your locality must be verified before voting.'; end if;
 select * into n from public.needs where id=p_need_id for update;
 if not found then raise exception 'This report could not be found.'; end if;
 if n.status in('rejected','duplicate','resolved','archived') then raise exception 'Voting is closed for this report.'; end if;
 if n.reporter_id=auth.uid() then raise exception 'You cannot vote on your own report.'; end if;
 if lower(trim(prof.state))<>lower(trim(n.state)) then raise exception 'Only verified residents of the affected state can participate in this report.'; end if;
 if n.report_mode='outside_verified_locality' then
   if n.locality_scope='lga' and lower(trim(prof.lga))<>lower(trim(n.lga)) then raise exception 'This report is limited to verified residents of the affected LGA.'; end if;
   if n.locality_scope='community' and (prof.locality_verification_level<>'community' or lower(trim(prof.lga))<>lower(trim(n.lga)) or lower(trim(prof.community))<>lower(trim(n.community))) then raise exception 'This report is limited to community-verified residents of the affected community.'; end if;
   if prof.locality_verification_level='community' and lower(trim(prof.lga))=lower(trim(n.lga)) and lower(trim(prof.community))=lower(trim(n.community)) then v_weight:=3; end if;
 else
   if n.locality_scope='lga' and lower(trim(prof.lga))<>lower(trim(n.lga)) then raise exception 'Only verified residents of the affected LGA can vote on this report.'; end if;
   if n.locality_scope='community' and (prof.locality_verification_level<>'community' or lower(trim(prof.lga))<>lower(trim(n.lga)) or lower(trim(prof.community))<>lower(trim(n.community))) then raise exception 'Only community-verified residents of the affected community can vote on this report.'; end if;
 end if;
 if p_vote_type='challenge' and (p_reason is null or length(trim(p_reason)) not between 30 and 150) then raise exception 'A challenge reason must contain between 30 and 150 characters.'; end if;
 select vote into previous_vote from public.need_votes where need_id=p_need_id and user_id=auth.uid(); first_action:=not found;
 insert into public.need_votes(need_id,user_id,vote,support_weight) values(p_need_id,auth.uid(),p_vote_type,case when p_vote_type='support' then v_weight else 1 end)
 on conflict(need_id,user_id) do update set vote=excluded.vote,support_weight=excluded.support_weight,updated_at=now();
 if p_vote_type='challenge' then
  insert into public.need_challenges(need_id,user_id,reason,is_public) values(p_need_id,auth.uid(),trim(p_reason),false)
  on conflict(need_id,user_id) do update set reason=excluded.reason,is_public=false,created_at=now();
 else delete from public.need_challenges where need_id=p_need_id and user_id=auth.uid(); end if;
 if first_action then
  if p_vote_type='support' then
   perform public.add_community_points(auth.uid(),3,'support_given',p_need_id,n.reporter_id,'support-given:'||p_need_id||':'||auth.uid(),'{"description":"Supported a community report"}'::jsonb);
   perform public.add_community_points(n.reporter_id,1,'support_received',p_need_id,auth.uid(),'support-received:'||p_need_id||':'||auth.uid(),'{"description":"Received community support"}'::jsonb);
  else perform public.add_community_points(auth.uid(),1,'challenge_submitted',p_need_id,n.reporter_id,'challenge-submitted:'||p_need_id||':'||auth.uid(),'{"description":"Submitted a report challenge"}'::jsonb); end if;
 elsif previous_vote is distinct from p_vote_type then
  if previous_vote='support' then
   perform public.add_community_points(auth.uid(),-3,'support_given',p_need_id,n.reporter_id,'support-given-reversal:'||p_need_id||':'||auth.uid(),'{"description":"Support withdrawn"}'::jsonb);
   perform public.add_community_points(n.reporter_id,-1,'support_received',p_need_id,auth.uid(),'support-received-reversal:'||p_need_id||':'||auth.uid(),'{"description":"Support withdrawn"}'::jsonb);
  elsif previous_vote='challenge' then perform public.add_community_points(auth.uid(),-1,'challenge_submitted',p_need_id,n.reporter_id,'challenge-reversal:'||p_need_id||':'||auth.uid(),'{"description":"Challenge withdrawn"}'::jsonb); end if;
  if p_vote_type='support' then
   perform public.add_community_points(auth.uid(),3,'support_given',p_need_id,n.reporter_id,'support-given-switch:'||p_need_id||':'||auth.uid(),'{"description":"Changed vote to support"}'::jsonb);
   perform public.add_community_points(n.reporter_id,1,'support_received',p_need_id,auth.uid(),'support-received-switch:'||p_need_id||':'||auth.uid(),'{"description":"Received support"}'::jsonb);
  else perform public.add_community_points(auth.uid(),1,'challenge_submitted',p_need_id,n.reporter_id,'challenge-switch:'||p_need_id||':'||auth.uid(),'{"description":"Changed vote to challenge"}'::jsonb); end if;
 end if;
 if p_vote_type='challenge' and (select count(*) from public.need_challenges where user_id=auth.uid() and created_at>now()-interval '1 hour')>=5 then
  insert into public.admin_security_alerts(actor_id,alert_type,details) values(auth.uid(),'high_challenge_volume',jsonb_build_object('report_id',p_need_id,'window','1 hour'));
 end if;
 return jsonb_build_object('success',true,'message','Your community vote has been recorded.','support_weight',case when p_vote_type='support' then v_weight else 0 end);
end;
$function$;
revoke all on function public.cast_need_vote(uuid,public.vote_type,text,boolean) from public,anon;
grant execute on function public.cast_need_vote(uuid,public.vote_type,text,boolean) to authenticated;

-- A bounded, self-notification endpoint for a user's own failed transfer attempt.
-- (The transfer RPC itself remains the authoritative balance/verification guard.)



-- Keep weighted support in the already-public aggregate table; never expose individual ballots.
ALTER TABLE public.need_vote_metrics ADD COLUMN IF NOT EXISTS weighted_support_count integer NOT NULL DEFAULT 0 CHECK(weighted_support_count>=0);
UPDATE public.need_vote_metrics m SET weighted_support_count=coalesce((select sum(v.support_weight)::integer from public.need_votes v where v.need_id=m.need_id and v.vote='support'),0);
CREATE OR REPLACE FUNCTION public.sync_need_vote_metrics()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
 IF TG_OP='INSERT' THEN
  INSERT INTO public.need_vote_metrics(need_id,support_count,challenge_count,weighted_support_count)
  VALUES(NEW.need_id,CASE WHEN NEW.vote='support' THEN 1 ELSE 0 END,CASE WHEN NEW.vote='challenge' THEN 1 ELSE 0 END,CASE WHEN NEW.vote='support' THEN NEW.support_weight ELSE 0 END)
  ON CONFLICT(need_id) DO UPDATE SET support_count=public.need_vote_metrics.support_count+EXCLUDED.support_count,challenge_count=public.need_vote_metrics.challenge_count+EXCLUDED.challenge_count,weighted_support_count=public.need_vote_metrics.weighted_support_count+EXCLUDED.weighted_support_count,updated_at=now();
  RETURN NEW;
 ELSIF TG_OP='DELETE' THEN
  UPDATE public.need_vote_metrics SET support_count=GREATEST(0,support_count-CASE WHEN OLD.vote='support' THEN 1 ELSE 0 END),challenge_count=GREATEST(0,challenge_count-CASE WHEN OLD.vote='challenge' THEN 1 ELSE 0 END),weighted_support_count=GREATEST(0,weighted_support_count-CASE WHEN OLD.vote='support' THEN OLD.support_weight ELSE 0 END),updated_at=now() WHERE need_id=OLD.need_id;
  RETURN OLD;
 ELSE
  UPDATE public.need_vote_metrics SET support_count=GREATEST(0,support_count-CASE WHEN OLD.vote='support' THEN 1 ELSE 0 END),challenge_count=GREATEST(0,challenge_count-CASE WHEN OLD.vote='challenge' THEN 1 ELSE 0 END),weighted_support_count=GREATEST(0,weighted_support_count-CASE WHEN OLD.vote='support' THEN OLD.support_weight ELSE 0 END),updated_at=now() WHERE need_id=OLD.need_id;
  INSERT INTO public.need_vote_metrics(need_id,support_count,challenge_count,weighted_support_count)
  VALUES(NEW.need_id,CASE WHEN NEW.vote='support' THEN 1 ELSE 0 END,CASE WHEN NEW.vote='challenge' THEN 1 ELSE 0 END,CASE WHEN NEW.vote='support' THEN NEW.support_weight ELSE 0 END)
  ON CONFLICT(need_id) DO UPDATE SET support_count=public.need_vote_metrics.support_count+EXCLUDED.support_count,challenge_count=public.need_vote_metrics.challenge_count+EXCLUDED.challenge_count,weighted_support_count=public.need_vote_metrics.weighted_support_count+EXCLUDED.weighted_support_count,updated_at=now();
  RETURN NEW;
 END IF;
END;
$fn$;
REVOKE ALL ON FUNCTION public.sync_need_vote_metrics() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS sync_need_vote_metrics_after_vote ON public.need_votes;
CREATE TRIGGER sync_need_vote_metrics_after_vote AFTER INSERT OR UPDATE OR DELETE ON public.need_votes FOR EACH ROW EXECUTE FUNCTION public.sync_need_vote_metrics();
CREATE OR REPLACE VIEW public.needs_with_metrics WITH (security_invoker=true) AS
SELECT n.id,n.reporter_id,n.title,n.description,n.category,n.state,n.lga,n.community,n.people_affected,n.urgency,n.suggested_solution,n.evidence,n.status,
 n.verification_score,n.urgency_score,n.duration_score,n.affected_score,n.verified_at,n.verified_by,n.resolution_note,n.created_at,n.updated_at,
 COALESCE(m.support_count,0)::integer AS support_count,COALESCE(m.challenge_count,0)::integer AS challenge_count,
 round(LEAST(100::bigint,COALESCE(m.weighted_support_count,m.support_count,0)::bigint)::numeric*0.25+n.verification_score::numeric*0.25+n.urgency_score::numeric*0.25+n.affected_score::numeric*0.15+LEAST(100::numeric,floor(EXTRACT(epoch FROM now()-n.created_at)/86400::numeric/30::numeric*10::numeric))*0.10)::integer AS priority_score,
 n.share_token,n.locality_scope,n.report_mode,COALESCE(m.weighted_support_count,0)::integer AS weighted_support_count
FROM public.needs n LEFT JOIN public.need_vote_metrics m ON m.need_id=n.id;
GRANT SELECT ON public.needs_with_metrics TO anon,authenticated;

REVOKE ALL ON FUNCTION public.fixit_queue_locality_push() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.fixit_queue_points_transfer_push() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.fixit_queue_referral_push() FROM PUBLIC,anon,authenticated;
ALTER TABLE public.fixit_video_guides ALTER COLUMN created_by SET DEFAULT auth.uid();

-- Shared eligibility guard for any future FixIt Token conversion endpoint.
CREATE OR REPLACE FUNCTION public.fixit_token_conversion_eligible()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='public'
AS $function$
  SELECT EXISTS(SELECT 1 FROM public.profiles WHERE id=auth.uid() AND locality_verified=true);
$function$;
REVOKE ALL ON FUNCTION public.fixit_token_conversion_eligible() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.fixit_token_conversion_eligible() TO authenticated;
