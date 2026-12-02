-- FixIt Foundation: initial Supabase schema
create extension if not exists pgcrypto;
create type public.fixit_role as enum ('user','moderator','verifier','admin');
create type public.need_status as enum ('submitted','under_review','verified','verified_qualified','rejected','duplicate','resolved','archived');
create type public.vote_type as enum ('support','challenge');
create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 display_name text not null default 'FixIt member',
 state text not null,
 lga text not null,
 community text not null,
 locality_verified boolean not null default false,
 role public.fixit_role not null default 'user',
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 constraint profile_locality_nonempty check(length(trim(state))>0 and length(trim(lga))>0 and length(trim(community))>0)
);
create table public.needs (
 id uuid primary key default gen_random_uuid(),
 reporter_id uuid not null references public.profiles(id) on delete restrict,
 title text not null check(length(trim(title)) between 8 and 110),
 description text not null check(length(trim(description)) between 25 and 2000),
 category text not null,
 state text not null,
 lga text not null,
 community text not null,
 people_affected bigint not null check(people_affected>0),
 urgency text not null default 'medium' check(urgency in ('low','medium','high','critical')),
 suggested_solution text,
 evidence text[] not null default '{}',
 status public.need_status not null default 'submitted',
 verification_score integer not null default 0 check(verification_score between 0 and 100),
 urgency_score integer not null default 0 check(urgency_score between 0 and 100),
 duration_score integer not null default 0 check(duration_score between 0 and 100),
 affected_score integer not null default 0 check(affected_score between 0 and 100),
 verified_at timestamptz,
 verified_by uuid references public.profiles(id),
 resolution_note text,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table public.need_votes (
 id uuid primary key default gen_random_uuid(),
 need_id uuid not null references public.needs(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 vote public.vote_type not null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(need_id,user_id)
);
create table public.need_challenges (
 id uuid primary key default gen_random_uuid(),
 need_id uuid not null references public.needs(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 reason text not null,
 evidence text[] not null default '{}',
 created_at timestamptz not null default now(),
 unique(need_id,user_id)
);

create table public.locality_verification_requests (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 state text not null, lga text not null, community text not null, evidence_note text not null check(length(trim(evidence_note))>=10),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 review_note text, reviewer_id uuid references public.profiles(id), created_at timestamptz not null default now(), reviewed_at timestamptz
);
create unique index one_pending_locality_request_per_user on public.locality_verification_requests(user_id) where status='pending';

create table public.government_agencies (
 id uuid primary key default gen_random_uuid(), name text not null, jurisdiction text not null,
 state text, lga text, contact_email text, contact_phone text, created_at timestamptz not null default now()
);
create table public.referrals (
 id uuid primary key default gen_random_uuid(), need_id uuid not null references public.needs(id),
 agency_id uuid references public.government_agencies(id), recipient_name text, sent_at timestamptz,
 status text not null default 'prepared' check(status in ('prepared','sent','received','acknowledged','under_consideration','accepted','implementation_started','completed','declined','unresolved')),
 response_note text, evidence text[] not null default '{}', created_by uuid references public.profiles(id), updated_at timestamptz not null default now()
);
create table public.interventions (
 id uuid primary key default gen_random_uuid(), need_id uuid not null references public.needs(id),
 title text not null, description text not null, status text not null default 'proposed' check(status in ('proposed','feasibility','fundraising','funded','implementation','completed','cancelled')),
 budget_ngn numeric(16,2) not null default 0 check(budget_ngn>=0), raised_ngn numeric(16,2) not null default 0 check(raised_ngn>=0), spent_ngn numeric(16,2) not null default 0 check(spent_ngn>=0),
 created_by uuid references public.profiles(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.donations (
 id uuid primary key default gen_random_uuid(), intervention_id uuid references public.interventions(id),
 donor_id uuid references public.profiles(id), donor_name text, amount_ngn numeric(16,2) not null check(amount_ngn>0),
 payment_reference text unique, payment_status text not null default 'pending' check(payment_status in ('pending','confirmed','failed','refunded')),
 is_anonymous boolean not null default false, created_at timestamptz not null default now()
);
create table public.audit_logs (
 id bigint generated always as identity primary key, actor_id uuid references public.profiles(id), action text not null,
 entity_type text not null, entity_id uuid, details jsonb not null default '{}', created_at timestamptz not null default now()
);
create index needs_location_idx on public.needs(state,lga,community);
create index needs_status_idx on public.needs(status,created_at desc);
create index votes_need_idx on public.need_votes(need_id,vote);
create index referrals_status_idx on public.referrals(status);
create index interventions_status_idx on public.interventions(status);

create or replace function public.is_staff() returns boolean language sql stable security definer set search_path=public as $$ select exists(select 1 from public.profiles where id=auth.uid() and role in ('admin','verifier','moderator')) $$;
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as $$ select exists(select 1 from public.profiles where id=auth.uid() and role='admin') $$;
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.profiles(id,display_name,state,lga,community)
 values(new.id,coalesce(new.raw_user_meta_data->>'display_name','FixIt member'),coalesce(new.raw_user_meta_data->>'state',''),coalesce(new.raw_user_meta_data->>'lga',''),coalesce(new.raw_user_meta_data->>'community',''));
 return new;
end; $$;
create trigger on_auth_user_created after insert on auth.users for each row execute procedure public.handle_new_user();

create or replace function public.review_locality_request(p_request_id uuid,p_approve boolean,p_note text default null) returns jsonb
language plpgsql security definer set search_path=public as $$
declare req public.locality_verification_requests%rowtype;
begin
 if not public.is_staff() then raise exception 'Authorised FixIt staff only.'; end if;
 select * into req from public.locality_verification_requests where id=p_request_id for update;
 if not found then raise exception 'Verification request not found.'; end if;
 if req.status<>'pending' then raise exception 'This request has already been reviewed.'; end if;
 update public.locality_verification_requests set status=case when p_approve then 'approved' else 'rejected' end, review_note=p_note, reviewer_id=auth.uid(), reviewed_at=now() where id=p_request_id;
 if p_approve then update public.profiles set locality_verified=true,state=req.state,lga=req.lga,community=req.community,updated_at=now() where id=req.user_id; end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,details) values(auth.uid(),case when p_approve then 'locality_approved' else 'locality_rejected' end,'locality_verification_request',p_request_id,jsonb_build_object('user_id',req.user_id,'note',p_note));
 return jsonb_build_object('success',true,'message',case when p_approve then 'Locality approved.' else 'Locality request rejected.' end);
end; $$;

create or replace function public.cast_need_vote(p_need_id uuid,p_vote_type public.vote_type,p_reason text default null) returns jsonb
language plpgsql security definer set search_path=public as $$
declare prof public.profiles%rowtype; n public.needs%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in to vote.'; end if;
 select * into prof from public.profiles where id=auth.uid();
 if not found or not prof.locality_verified then raise exception 'Your locality must be verified before voting.'; end if;
 select * into n from public.needs where id=p_need_id;
 if not found then raise exception 'This report could not be found.'; end if;
 if n.status in ('rejected','duplicate','resolved','archived') then raise exception 'Voting is closed for this report.'; end if;
 if lower(trim(prof.state))<>lower(trim(n.state)) or lower(trim(prof.lga))<>lower(trim(n.lga)) or lower(trim(prof.community))<>lower(trim(n.community)) then
   raise exception 'Only verified residents of the affected community can vote on this report.';
 end if;
 if p_vote_type='challenge' and (p_reason is null or length(trim(p_reason))<10) then raise exception 'A challenge must include a specific reason of at least 10 characters.'; end if;
 insert into public.need_votes(need_id,user_id,vote) values(p_need_id,auth.uid(),p_vote_type)
 on conflict(need_id,user_id) do update set vote=excluded.vote,updated_at=now();
 if p_vote_type='challenge' then
   insert into public.need_challenges(need_id,user_id,reason) values(p_need_id,auth.uid(),trim(p_reason))
   on conflict(need_id,user_id) do update set reason=excluded.reason,created_at=now();
 else
   delete from public.need_challenges where need_id=p_need_id and user_id=auth.uid();
 end if;
 return jsonb_build_object('success',true,'message','Your community vote has been recorded.');
end; $$;

create or replace function public.calculate_need_scores() returns trigger language plpgsql as $$
begin
 new.urgency_score := case new.urgency when 'critical' then 100 when 'high' then 75 when 'medium' then 45 else 20 end;
 new.affected_score := least(100, greatest(0, round(20 * ln(greatest(1,new.people_affected)::numeric))::integer));
 new.duration_score := least(100, greatest(0, floor(extract(epoch from (now()-coalesce(new.created_at,now())))/86400/30*10)::integer));
 new.updated_at := now();
 return new;
end; $$;
create trigger needs_calculate_scores before insert or update of urgency,people_affected,created_at on public.needs for each row execute function public.calculate_need_scores();

create or replace view public.needs_with_metrics as
select n.*,
 count(v.id) filter(where v.vote='support')::integer as support_count,
 count(v.id) filter(where v.vote='challenge')::integer as challenge_count,
 round((least(100,count(v.id) filter(where v.vote='support'))*0.25 + n.verification_score*0.25 + n.urgency_score*0.25 + n.affected_score*0.15 + least(100,floor(extract(epoch from (now()-n.created_at))/86400/30*10))*0.10))::integer as priority_score
from public.needs n left join public.need_votes v on v.need_id=n.id
group by n.id;

alter table public.profiles enable row level security;
alter table public.needs enable row level security;
alter table public.need_votes enable row level security;
alter table public.need_challenges enable row level security;
alter table public.government_agencies enable row level security;
alter table public.locality_verification_requests enable row level security;
alter table public.referrals enable row level security;
alter table public.interventions enable row level security;
alter table public.donations enable row level security;
alter table public.audit_logs enable row level security;
create policy "profiles authenticated read" on public.profiles for select to authenticated using (true);
-- Profile locality and role changes are deliberately not client-writable. Use a reviewed staff workflow.

create policy "needs public read" on public.needs for select to anon,authenticated using(true);
create policy "verified users submit needs" on public.needs for insert to authenticated with check(reporter_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid()));
create policy "staff update needs" on public.needs for update to authenticated using(public.is_staff()) with check(public.is_staff());
create policy "users read own vote" on public.need_votes for select to authenticated using(user_id=auth.uid() or public.is_staff());
create policy "challenges own insert" on public.need_challenges for insert to authenticated with check(user_id=auth.uid());
create policy "staff read challenges" on public.need_challenges for select to authenticated using(public.is_staff());
create policy "users create own locality request" on public.locality_verification_requests for insert to authenticated with check(user_id=auth.uid());
create policy "users read own locality request" on public.locality_verification_requests for select to authenticated using(user_id=auth.uid() or public.is_staff());
create policy "staff review locality requests" on public.locality_verification_requests for update to authenticated using(public.is_staff()) with check(public.is_staff());
create policy "agencies public read" on public.government_agencies for select to anon,authenticated using(true);
create policy "admin manage agencies" on public.government_agencies for all to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "referrals public read" on public.referrals for select to anon,authenticated using(true);
create policy "staff manage referrals" on public.referrals for all to authenticated using(public.is_staff()) with check(public.is_staff());
create policy "interventions public read" on public.interventions for select to anon,authenticated using(true);
create policy "staff manage interventions" on public.interventions for all to authenticated using(public.is_staff()) with check(public.is_staff());
create policy "public read confirmed donations only" on public.donations for select to anon,authenticated using(payment_status='confirmed' and is_anonymous=false);
create policy "staff manage donations" on public.donations for all to authenticated using(public.is_staff()) with check(public.is_staff());
create policy "admin read audit logs" on public.audit_logs for select to authenticated using(public.is_admin());
create policy "staff write audit logs" on public.audit_logs for insert to authenticated with check(public.is_staff());

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('need-evidence','need-evidence',false,8388608,array['image/jpeg','image/png','image/webp']) on conflict(id) do nothing;
create policy "users upload own evidence" on storage.objects for insert to authenticated with check(bucket_id='need-evidence' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "authenticated read evidence" on storage.objects for select to authenticated using(bucket_id='need-evidence' and (storage.foldername(name))[1]=auth.uid()::text or bucket_id='need-evidence' and public.is_staff());
create policy "users delete own evidence" on storage.objects for delete to authenticated using(bucket_id='need-evidence' and (storage.foldername(name))[1]=auth.uid()::text);
