create or replace function public.engagement_get_state()
returns jsonb language sql security definer set search_path = '' as $$
  select jsonb_build_object(
    'profiles', coalesce((select jsonb_agg(to_jsonb(p)) from public.profiles p), '[]'::jsonb),
    'engagement', coalesce((select jsonb_agg(to_jsonb(e)) from private.user_engagement e), '[]'::jsonb),
    'pending_locality_user_ids', coalesce((select jsonb_agg(distinct r.user_id) from public.locality_verification_requests r where r.status = 'pending'), '[]'::jsonb)
  );
$$;

create or replace function public.engagement_update_user(p_user_id uuid, p_patch jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_patch ? 'locality_reminder_count' then
    update private.user_engagement set locality_reminder_count = (p_patch->>'locality_reminder_count')::integer, last_locality_reminder_at = (p_patch->>'last_locality_reminder_at')::timestamptz where user_id = p_user_id;
  elsif p_patch ? 'last_weekly_engagement_at' then
    update private.user_engagement set last_weekly_engagement_at = (p_patch->>'last_weekly_engagement_at')::timestamptz where user_id = p_user_id;
  elsif p_patch ? 'engagement_emails_enabled' then
    update private.user_engagement set engagement_emails_enabled = (p_patch->>'engagement_emails_enabled')::boolean, engagement_unsubscribed_at = (p_patch->>'engagement_unsubscribed_at')::timestamptz where user_id = p_user_id;
  elsif p_patch ? 'warning_85_sent_at' then
    update private.user_engagement set warning_85_sent_at = (p_patch->>'warning_85_sent_at')::timestamptz where user_id = p_user_id;
  elsif p_patch ? 'warning_87_sent_at' then
    update private.user_engagement set warning_87_sent_at = (p_patch->>'warning_87_sent_at')::timestamptz where user_id = p_user_id;
  elsif p_patch ? 'warning_89_sent_at' then
    update private.user_engagement set warning_89_sent_at = (p_patch->>'warning_89_sent_at')::timestamptz where user_id = p_user_id;
  else raise exception 'Unsupported engagement update'; end if;
end; $$;

create or replace function public.engagement_log_email(p_user_id uuid, p_email_type text, p_provider_message_id text, p_metadata jsonb default '{}'::jsonb)
returns void language sql security definer set search_path = '' as $$
  insert into private.email_delivery_log(user_id,email_type,provider_message_id,metadata) values (p_user_id,p_email_type,p_provider_message_id,coalesce(p_metadata,'{}'::jsonb));
$$;

revoke all on function public.engagement_get_state() from public, anon, authenticated;
revoke all on function public.engagement_update_user(uuid,jsonb) from public, anon, authenticated;
revoke all on function public.engagement_log_email(uuid,text,text,jsonb) from public, anon, authenticated;
grant execute on function public.engagement_get_state() to service_role;
grant execute on function public.engagement_update_user(uuid,jsonb) to service_role;
grant execute on function public.engagement_log_email(uuid,text,text,jsonb) to service_role;
