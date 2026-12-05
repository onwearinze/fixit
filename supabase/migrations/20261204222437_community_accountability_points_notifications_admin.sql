
create table if not exists public.community_points_ledger (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 points integer not null check(points<>0), event_type text not null, report_id uuid references public.needs(id) on delete set null,
 related_user_id uuid references public.profiles(id) on delete set null, idempotency_key text not null unique,
 details jsonb not null default '{}'::jsonb, created_at timestamptz not null default now()
);
create index if not exists community_points_user_created_idx on public.community_points_ledger(user_id,created_at desc);
alter table public.community_points_ledger enable row level security;
drop policy if exists "users read own community points" on public.community_points_ledger;
create policy "users read own community points" on public.community_points_ledger for select to authenticated using(user_id=auth.uid() or public.is_staff());

create table if not exists public.community_notifications (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 kind text not null,title text not null,message text not null,report_id uuid references public.needs(id) on delete cascade,
 read_at timestamptz,created_at timestamptz not null default now()
);
create index if not exists community_notifications_user_idx on public.community_notifications(user_id,created_at desc);
alter table public.community_notifications enable row level security;
drop policy if exists "users read own notifications" on public.community_notifications;
create policy "users read own notifications" on public.community_notifications for select to authenticated using(user_id=auth.uid() or public.is_staff());
drop policy if exists "users mark own notifications read" on public.community_notifications;
create policy "users mark own notifications read" on public.community_notifications for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());

create table if not exists public.report_status_history (
 id uuid primary key default gen_random_uuid(),report_id uuid not null references public.needs(id) on delete cascade,
 old_status text,new_status text not null,changed_by uuid references public.profiles(id) on delete set null,
 note text,created_at timestamptz not null default now()
);
create index if not exists report_status_history_report_idx on public.report_status_history(report_id,created_at);
alter table public.report_status_history enable row level security;
drop policy if exists "public read report status history" on public.report_status_history;
create policy "public read report status history" on public.report_status_history for select to anon,authenticated using(true);

create table if not exists public.admin_security_alerts (
 id uuid primary key default gen_random_uuid(),actor_id uuid references public.profiles(id) on delete set null,
 alert_type text not null,details jsonb not null default '{}'::jsonb,
 status text not null default 'open' check(status in('open','reviewed','dismissed')),
 created_at timestamptz not null default now(),reviewed_by uuid references public.profiles(id) on delete set null,reviewed_at timestamptz
);
alter table public.admin_security_alerts enable row level security;
drop policy if exists "admins read security alerts" on public.admin_security_alerts;
create policy "admins read security alerts" on public.admin_security_alerts for select to authenticated using(public.is_admin());
drop policy if exists "admins update security alerts" on public.admin_security_alerts;
create policy "admins update security alerts" on public.admin_security_alerts for update to authenticated using(public.is_admin()) with check(public.is_admin());

alter table public.govrep_applications add column if not exists reapply_after timestamptz;
create index if not exists govrep_applications_user_created_idx on public.govrep_applications(user_id,created_at desc);

create or replace function public.community_badge_for_points(p_points bigint)
returns text language sql immutable as $$
 select case when coalesce(p_points,0)>=10000000 then 'Community OG'
 when coalesce(p_points,0)>=1000000 then 'Community Leader'
 when coalesce(p_points,0)>=100000 then 'Community Champion'
 when coalesce(p_points,0)>=10000 then 'Community Advocate'
 when coalesce(p_points,0)>=1000 then 'Community Supporter'
 when coalesce(p_points,0)>=1 then 'Beginner' else 'New Contributor' end
$$;
create or replace view public.community_member_reputation with(security_invoker=true) as
select p.id as user_id,coalesce(sum(l.points),0)::bigint as total_points,
public.community_badge_for_points(coalesce(sum(l.points),0)::bigint) as badge
from public.profiles p left join public.community_points_ledger l on l.user_id=p.id group by p.id;
grant select on public.community_member_reputation to anon,authenticated;

create or replace function public.add_community_points(p_user_id uuid,p_points integer,p_event_type text,p_report_id uuid,p_related_user_id uuid,p_key text,p_details jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path=public as $$
begin
 if p_user_id is null or p_points=0 then return; end if;
 insert into public.community_points_ledger(user_id,points,event_type,report_id,related_user_id,idempotency_key,details)
 values(p_user_id,p_points,p_event_type,p_report_id,p_related_user_id,p_key,coalesce(p_details,'{}'::jsonb))
 on conflict(idempotency_key) do nothing;
end $$;
revoke all on function public.add_community_points(uuid,integer,text,uuid,uuid,text,jsonb) from public,anon,authenticated;

create or replace function public.notify_community_user(p_user_id uuid,p_kind text,p_title text,p_message text,p_report_id uuid default null)
returns void language plpgsql security definer set search_path=public as $$
begin if p_user_id is not null then insert into public.community_notifications(user_id,kind,title,message,report_id) values(p_user_id,p_kind,p_title,p_message,p_report_id); end if; end $$;
revoke all on function public.notify_community_user(uuid,text,text,text,uuid) from public,anon,authenticated;

create or replace function public.cast_need_vote(p_need_id uuid,p_vote_type public.vote_type,p_reason text default null,p_challenger_public boolean default false)
returns jsonb language plpgsql security definer set search_path=public as $$
declare prof public.profiles%rowtype; n public.needs%rowtype; previous_vote public.vote_type; first_action boolean;
begin
 if auth.uid() is null then raise exception 'Sign in to vote.'; end if;
 select * into prof from public.profiles where id=auth.uid();
 if not found or not prof.locality_verified then raise exception 'Your locality must be verified before voting.'; end if;
 select * into n from public.needs where id=p_need_id for update;
 if not found then raise exception 'This report could not be found.'; end if;
 if n.status in('rejected','duplicate','resolved','archived') then raise exception 'Voting is closed for this report.'; end if;
 if n.reporter_id=auth.uid() then raise exception 'You cannot vote on your own report.'; end if;
 if lower(trim(prof.state))<>lower(trim(n.state)) or lower(trim(prof.lga))<>lower(trim(n.lga)) or lower(trim(prof.community))<>lower(trim(n.community)) then raise exception 'Only verified residents of the affected community can vote on this report.'; end if;
 if p_vote_type='challenge' and (p_reason is null or length(trim(p_reason)) not between 30 and 150) then raise exception 'A challenge reason must contain between 30 and 150 characters.'; end if;
 select vote into previous_vote from public.need_votes where need_id=p_need_id and user_id=auth.uid();
 first_action:=not found;
 insert into public.need_votes(need_id,user_id,vote) values(p_need_id,auth.uid(),p_vote_type)
 on conflict(need_id,user_id) do update set vote=excluded.vote,updated_at=now();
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
 return jsonb_build_object('success',true,'message','Your community vote has been recorded.');
end $$;

create or replace function public.handle_report_status_change()
returns trigger language plpgsql security definer set search_path=public as $$
declare v record;
begin
 if old.status is distinct from new.status then
  insert into public.report_status_history(report_id,old_status,new_status,changed_by,note) values(new.id,old.status::text,new.status::text,auth.uid(),new.resolution_note);
  perform public.notify_community_user(new.reporter_id,'report_status','Report status updated','Your report "'||left(new.title,100)||'" is now '||replace(new.status::text,'_',' ')||'.',new.id);
  if new.status='rejected' and old.status<>'rejected' then
   for v in select user_id,vote from public.need_votes where need_id=new.id loop
    if v.vote='support' then
     perform public.add_community_points(v.user_id,-3,'rejected_report_support_reversal',new.id,new.reporter_id,'rejected-support-reversal:'||new.id||':'||v.user_id,'{"description":"Support points reversed because admin rejected the report"}'::jsonb);
    elsif v.vote='challenge' then
     perform public.add_community_points(v.user_id,2,'challenge_upheld',new.id,new.reporter_id,'challenge-upheld:'||new.id||':'||v.user_id,'{"description":"Challenge upheld after admin rejection"}'::jsonb);
    end if;
   end loop;
   perform public.notify_community_user(new.reporter_id,'report_rejected','Report rejected','Your report did not meet FixIt verification requirements. Review the admin feedback.',new.id);
  end if;
 end if;
 return new;
end $$;
drop trigger if exists needs_status_history_and_rewards on public.needs;
create trigger needs_status_history_and_rewards after update of status on public.needs for each row execute function public.handle_report_status_change();

create or replace function public.notify_report_milestone()
returns trigger language plpgsql security definer set search_path=public as $$
declare reporter uuid; report_title text; rid uuid;
begin
 select n.reporter_id,n.title,n.id into reporter,report_title,rid from public.needs n where n.id=new.need_id;
 perform public.notify_community_user(reporter,'report_update','Report progress updated','A progress milestone was added to "'||left(report_title,100)||'".',rid);
 return new;
end $$;
drop trigger if exists notify_new_report_milestone on public.need_milestones;
create trigger notify_new_report_milestone after insert on public.need_milestones for each row execute function public.notify_report_milestone();

create or replace function public.notify_milestone_update()
returns trigger language plpgsql security definer set search_path=public as $$
declare reporter uuid; rid uuid; report_title text;
begin
 select n.reporter_id,n.id,n.title into reporter,rid,report_title from public.need_milestones m join public.needs n on n.id=m.need_id where m.id=new.milestone_id;
 perform public.notify_community_user(reporter,'report_update','New report update','A progress update was added to "'||left(report_title,100)||'".',rid);
 return new;
end $$;
drop trigger if exists notify_new_milestone_update on public.need_milestone_updates;
create trigger notify_new_milestone_update after insert on public.need_milestone_updates for each row execute function public.notify_milestone_update();

create or replace function public.get_nearby_duplicate_reports(p_title text,p_state text,p_lga text,p_community text,p_exclude_id uuid default null)
returns table(id uuid,title text,community text,lga text,state text,status text,created_at timestamptz)
language sql stable security invoker set search_path=public as $$
 select n.id,n.title,n.community,n.lga,n.state,n.status::text,n.created_at from public.needs n
 where lower(trim(n.state))=lower(trim(p_state)) and lower(trim(n.lga))=lower(trim(p_lga))
 and (coalesce(trim(p_community),'')='' or lower(trim(n.community))=lower(trim(p_community)))
 and n.id is distinct from p_exclude_id and n.status not in('rejected','duplicate','archived')
 and n.created_at>now()-interval '180 days'
 and (lower(n.title)=lower(trim(p_title)) or lower(n.title) like '%'||lower(trim(p_title))||'%' or lower(trim(p_title)) like '%'||lower(n.title)||'%')
 order by n.created_at desc limit 5
$$;
grant execute on function public.get_nearby_duplicate_reports(text,text,text,text,uuid) to authenticated;

create or replace function public.get_my_community_points()
returns jsonb language sql stable security invoker set search_path=public as $$
 select jsonb_build_object('total_points',coalesce(sum(points),0),'badge',public.community_badge_for_points(coalesce(sum(points),0)::bigint),
 'recent',coalesce(jsonb_agg(jsonb_build_object('points',points,'event_type',event_type,'created_at',created_at,'details',details) order by created_at desc) filter(where id is not null),'[]'::jsonb))
 from public.community_points_ledger where user_id=auth.uid()
$$;
grant execute on function public.get_my_community_points() to authenticated;

create or replace function public.mark_my_notifications_read(p_notification_ids uuid[] default null)
returns integer language plpgsql security invoker set search_path=public as $$
declare changed integer;
begin update public.community_notifications set read_at=now() where user_id=auth.uid() and read_at is null and (p_notification_ids is null or id=any(p_notification_ids)); get diagnostics changed=row_count; return changed; end $$;
grant execute on function public.mark_my_notifications_read(uuid[]) to authenticated;

create or replace function public.guard_govrep_reapplication()
returns trigger language plpgsql security definer set search_path=public as $$
declare last_rejected timestamptz;
begin
 if exists(select 1 from public.govrep_applications a where a.user_id=new.user_id and a.status='pending' and a.id is distinct from new.id) then raise exception 'You already have a pending Government Representative application.'; end if;
 select coalesce(reapply_after,reviewed_at+interval '90 days') into last_rejected from public.govrep_applications
 where user_id=new.user_id and status='rejected' order by reviewed_at desc nulls last limit 1;
 if last_rejected is not null and now()<last_rejected then raise exception using message=format('You may reapply after %s.',to_char(last_rejected,'DD Mon YYYY')); end if;
 return new;
end $$;
drop trigger if exists govrep_reapplication_guard on public.govrep_applications;
create trigger govrep_reapplication_guard before insert on public.govrep_applications for each row execute function public.guard_govrep_reapplication();

create or replace function public.notify_govrep_application_decision()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if old.status is distinct from new.status and new.status in('approved','rejected','revoked') then
  if new.status='rejected' then new.reapply_after:=now()+interval '90 days'; end if;
  perform public.notify_community_user(new.user_id,'application_decision','Application decision','Your Government Representative application has been '||new.status||'.',null);
 end if;
 return new;
end $$;
drop trigger if exists govrep_application_decision_notice on public.govrep_applications;
create trigger govrep_application_decision_notice before update of status on public.govrep_applications for each row execute function public.notify_govrep_application_decision();

create or replace function public.notify_locality_review()
returns trigger language plpgsql security definer set search_path=public as $$
begin if old.status is distinct from new.status and new.status in('approved','rejected') then perform public.notify_community_user(new.user_id,'locality_decision','Locality verification decision','Your locality verification request has been '||new.status||'.',null); end if; return new; end $$;
drop trigger if exists locality_review_notice on public.locality_verification_requests;
create trigger locality_review_notice after update of status on public.locality_verification_requests for each row execute function public.notify_locality_review();

update public.need_challenges set is_public=false where is_public=true;
