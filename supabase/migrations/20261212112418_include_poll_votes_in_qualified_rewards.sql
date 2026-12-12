create or replace function public.fixit_user_qualifying_points(p_user_id uuid)
returns bigint language sql stable security definer set search_path=public as $$
 with lots as (
  select l.report_id,
   case
    when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
    when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
    else coalesce(l.details->>'origin_event_type',l.event_type)
   end origin_event_type,
   coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) origin_user_id,
   sum(l.points)::bigint amount
  from public.community_points_ledger l
  where l.user_id=p_user_id and l.report_id is not null
  group by l.report_id,
   case
    when coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' then 'support_given'
    when coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' then 'challenge_submitted'
    else coalesce(l.details->>'origin_event_type',l.event_type)
   end,
   coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
 ), report_points as (
  select greatest(coalesce(sum(case
   when n.status::text in ('verified','verified_qualified') then lots.amount
   when n.status::text='rejected' and lots.origin_event_type='challenge_submitted'
    and exists(select 1 from public.need_votes v where v.need_id=n.id and v.user_id=lots.origin_user_id and v.vote::text='challenge') then lots.amount
   else 0 end),0)::bigint,0) amount
  from lots join public.needs n on n.id=lots.report_id
 ), other_qualified as (
  select coalesce(sum(points),0)::bigint amount from public.community_points_ledger
  where user_id=p_user_id and event_type in ('referral_qualified','referral_revoked','poll_vote')
 )
 select (select amount from report_points)+(select amount from other_qualified);
$$;
revoke all on function public.fixit_user_qualifying_points(uuid) from public,anon,authenticated;

create or replace function public.get_my_reward_summary()
returns jsonb language plpgsql stable set search_path=public as $$
declare v_earned bigint; v_qualifying bigint; v_transfers bigint; v_balance bigint; v_pubid text; v_recent jsonb;
begin
 select coalesce(sum(points) filter(where event_type not in ('points_transfer_in','points_transfer_out')),0)::bigint,
        coalesce(sum(points) filter(where event_type='points_transfer_in'),0)::bigint,
        coalesce(sum(points),0)::bigint
 into v_earned,v_transfers,v_balance
 from public.community_points_ledger where user_id=auth.uid();
 v_qualifying:=public.fixit_user_qualifying_points(auth.uid());
 select public_id into v_pubid from public.profiles where id=auth.uid();
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'points',points,'event_type',event_type,'created_at',created_at,'details',details) order by created_at desc),'[]'::jsonb)
 into v_recent from (select * from public.community_points_ledger where user_id=auth.uid() order by created_at desc limit 12) x;
 return jsonb_build_object('earned_points',v_earned,'qualifying_points',v_qualifying,'transferred_points',v_transfers,'points_balance',v_balance,
  'badge',public.community_badge_for_points(v_qualifying),'public_id',v_pubid,'recent',v_recent);
end $$;
revoke all on function public.get_my_reward_summary() from public,anon;
grant execute on function public.get_my_reward_summary() to authenticated;
