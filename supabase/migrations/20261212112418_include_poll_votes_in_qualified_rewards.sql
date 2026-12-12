CREATE OR REPLACE FUNCTION public.fixit_user_qualifying_points(p_user_id uuid)
RETURNS bigint LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
WITH lots AS (
 SELECT l.report_id, CASE WHEN coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' THEN 'support_given' WHEN coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' THEN 'challenge_submitted' ELSE coalesce(l.details->>'origin_event_type',l.event_type) END origin_event_type,
 coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id) origin_user_id,sum(l.points)::bigint amount
 FROM public.community_points_ledger l WHERE l.user_id=p_user_id AND l.report_id IS NOT NULL
 GROUP BY l.report_id,CASE WHEN coalesce(l.details->>'origin_event_type',l.event_type)='rejected_report_support_reversal' THEN 'support_given' WHEN coalesce(l.details->>'origin_event_type',l.event_type)='challenge_upheld' THEN 'challenge_submitted' ELSE coalesce(l.details->>'origin_event_type',l.event_type) END,coalesce(nullif(l.details->>'origin_user_id','')::uuid,l.user_id)
), report_points AS (
 SELECT greatest(coalesce(sum(CASE WHEN n.status::text IN ('verified','verified_qualified') THEN lots.amount WHEN n.status::text='rejected' AND lots.origin_event_type='challenge_submitted' AND EXISTS(SELECT 1 FROM public.need_votes v WHERE v.need_id=n.id AND v.user_id=lots.origin_user_id AND v.vote::text='challenge') THEN lots.amount ELSE 0 END),0)::bigint,0) amount FROM lots JOIN public.needs n ON n.id=lots.report_id
), other_points AS (
 SELECT coalesce(sum(points),0)::bigint amount FROM public.community_points_ledger WHERE user_id=p_user_id AND event_type IN ('referral_qualified','referral_revoked','poll_vote')
) SELECT (SELECT amount FROM report_points)+(SELECT amount FROM other_points); $$;
REVOKE ALL ON FUNCTION public.fixit_user_qualifying_points(uuid) FROM public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.get_my_reward_summary()
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=public AS $$
DECLARE v_earned bigint; v_qualifying bigint; v_transfers bigint; v_balance bigint; v_pubid text; v_recent jsonb;
BEGIN
 SELECT coalesce(sum(points) FILTER(WHERE event_type NOT IN ('points_transfer_in','points_transfer_out')),0)::bigint,coalesce(sum(points) FILTER(WHERE event_type='points_transfer_in'),0)::bigint,coalesce(sum(points),0)::bigint INTO v_earned,v_transfers,v_balance FROM public.community_points_ledger WHERE user_id=auth.uid();
 v_qualifying:=public.fixit_user_qualifying_points(auth.uid()); SELECT public_id INTO v_pubid FROM public.profiles WHERE id=auth.uid();
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'points',points,'event_type',event_type,'created_at',created_at,'details',details) ORDER BY created_at DESC),'[]'::jsonb) INTO v_recent FROM (SELECT * FROM public.community_points_ledger WHERE user_id=auth.uid() ORDER BY created_at DESC LIMIT 12) x;
 RETURN jsonb_build_object('earned_points',v_earned,'qualifying_points',v_qualifying,'transferred_points',v_transfers,'points_balance',v_balance,'badge',public.community_badge_for_points(v_qualifying),'public_id',v_pubid,'recent',v_recent);
END; $$;
REVOKE ALL ON FUNCTION public.get_my_reward_summary() FROM public,anon; GRANT EXECUTE ON FUNCTION public.get_my_reward_summary() TO authenticated;
