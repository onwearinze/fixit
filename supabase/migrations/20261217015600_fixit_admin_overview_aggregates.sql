-- Admin-only aggregate dashboard. Returns counts only; demographic rows never leave SQL.
CREATE OR REPLACE FUNCTION public.get_fixit_admin_overview()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin()
     OR COALESCE(auth.jwt()->>'aal','aal1') <> 'aal2' THEN
    RAISE EXCEPTION 'Administrator authenticator verification (AAL2) is required.';
  END IF;

  SELECT jsonb_build_object(
    'users_total',(SELECT count(*) FROM public.profiles),
    'users_verified',(SELECT count(*) FROM public.profiles WHERE locality_verified IS TRUE),
    'users_not_verified',(SELECT count(*) FROM public.profiles WHERE locality_verified IS NOT TRUE),
    'registrations_today',(SELECT count(*) FROM public.profiles WHERE created_at >= (date_trunc('day',now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos')),
    'registrations_week',(SELECT count(*) FROM public.profiles WHERE created_at >= (date_trunc('week',now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos')),
    'registrations_month',(SELECT count(*) FROM public.profiles WHERE created_at >= (date_trunc('month',now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos')),
    'dau_daily_visit',(SELECT count(DISTINCT user_id) FROM public.community_points_ledger WHERE event_type='daily_visit' AND created_at >= (date_trunc('day',now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos')),
    'wau_daily_visit',(SELECT count(DISTINCT user_id) FROM public.community_points_ledger WHERE event_type='daily_visit' AND created_at >= (date_trunc('week',now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos')),
    'mau_daily_visit',(SELECT count(DISTINCT user_id) FROM public.community_points_ledger WHERE event_type='daily_visit' AND created_at >= (date_trunc('month',now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos')),
    'gender_male',(SELECT count(*) FROM public.profile_demographics WHERE gender='male'),
    'gender_female',(SELECT count(*) FROM public.profile_demographics WHERE gender='female'),
    'gender_prefer_not_to_say',(SELECT count(*) FROM public.profile_demographics WHERE gender='prefer_not_to_say'),
    'gender_not_declared',GREATEST(0,(SELECT count(*) FROM public.profiles)-(SELECT count(*) FROM public.profile_demographics)),
    'reports_total',(SELECT count(*) FROM public.needs),
    'reports_submitted',(SELECT count(*) FROM public.needs WHERE status::text='submitted'),
    'reports_under_review',(SELECT count(*) FROM public.needs WHERE status::text='under_review'),
    'reports_verified',(SELECT count(*) FROM public.needs WHERE status::text IN ('verified','verified_qualified')),
    'reports_rejected',(SELECT count(*) FROM public.needs WHERE status::text='rejected'),
    'reports_resolved',(SELECT count(*) FROM public.needs WHERE status::text='resolved'),
    'support_actions',(SELECT count(*) FROM public.need_votes WHERE vote::text='support'),
    'challenge_actions',(SELECT count(*) FROM public.need_votes WHERE vote::text='challenge'),
    'locality_requests_pending',(SELECT count(*) FROM public.locality_verification_requests WHERE status='pending'),
    'polls_total',(SELECT count(*) FROM public.voting_polls),
    'poll_ballots_total',(SELECT count(*) FROM public.voting_ballots),
    'govrep_claims_total',(SELECT count(*) FROM public.govrep_claims),
    'govrep_assessments_total',(SELECT count(*) FROM public.govrep_claim_votes),
    'govrep_applications_total',(SELECT count(*) FROM public.govrep_applications),
    'govrep_applications_pending',(SELECT count(*) FROM public.govrep_applications WHERE status='pending'),
    'govrep_approved',(SELECT count(*) FROM public.govrep_applications WHERE status='approved'),
    'volunteer_applications_total',(SELECT count(*) FROM public.volunteer_applications),
    'volunteers_approved',(SELECT count(*) FROM public.volunteer_applications WHERE status='approved'),
    'impact_projects_total',(SELECT count(*) FROM public.fixit_impact_projects),
    'points_outstanding_total',(SELECT COALESCE(SUM(points),0) FROM public.community_points_ledger),
    'qualifying_points_total',(SELECT COALESCE(SUM(public.fixit_user_qualifying_points(id)),0) FROM public.profiles),
    'points_transfers_out',(SELECT count(*) FROM public.community_points_ledger WHERE event_type='points_transfer_out'),
    'points_transfers_in',(SELECT count(*) FROM public.community_points_ledger WHERE event_type='points_transfer_in'),
    'last_updated',now()
  ) INTO result;
  RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION public.get_fixit_admin_overview() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_fixit_admin_overview() TO authenticated;
