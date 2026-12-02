create or replace function public.submit_locality_location_request(
  p_evidence_note text,
  p_latitude double precision default null,
  p_longitude double precision default null,
  p_accuracy_m double precision default null,
  p_location_captured_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_request_id uuid;
  v_result text;
begin
  if v_user_id is null then
    raise exception 'Please sign in first.';
  end if;

  if p_evidence_note is null or length(trim(p_evidence_note)) < 10 then
    raise exception 'Please provide at least 10 characters of verification evidence.';
  end if;

  if (p_latitude is null) <> (p_longitude is null) then
    raise exception 'Both GPS coordinates must be supplied together.';
  end if;

  if p_latitude is not null and
     (p_latitude not between -90 and 90 or p_longitude not between -180 and 180) then
    raise exception 'Invalid GPS coordinates.';
  end if;

  if p_accuracy_m is not null and p_accuracy_m <= 0 then
    raise exception 'Invalid GPS accuracy.';
  end if;

  v_result := case
    when p_latitude is not null then 'location_captured'
    else 'unavailable'
  end;

  select id into v_request_id
  from public.locality_verification_requests
  where user_id = v_user_id and status = 'pending'
  order by created_at desc
  limit 1
  for update;

  if v_request_id is not null then
    update public.locality_verification_requests
    set evidence_note = trim(p_evidence_note),
        latitude = p_latitude,
        longitude = p_longitude,
        accuracy_m = p_accuracy_m,
        location_captured_at = p_location_captured_at,
        location_result = v_result,
        verification_method = case
          when p_latitude is not null then 'device_location'
          else 'manual'
        end
    where id = v_request_id;
  else
    insert into public.locality_verification_requests (
      user_id, state, lga, community, evidence_note,
      latitude, longitude, accuracy_m, location_captured_at,
      location_result, verification_method
    )
    select
      p.id, p.state, p.lga, p.community, trim(p_evidence_note),
      p_latitude, p_longitude, p_accuracy_m, p_location_captured_at,
      v_result,
      case when p_latitude is not null then 'device_location' else 'manual' end
    from public.profiles p
    where p.id = v_user_id
    returning id into v_request_id;
  end if;

  return jsonb_build_object(
    'success', true,
    'request_id', v_request_id,
    'location_result', v_result
  );
end;
$$;

revoke all on function public.submit_locality_location_request(text,double precision,double precision,double precision,timestamptz) from public;
grant execute on function public.submit_locality_location_request(text,double precision,double precision,double precision,timestamptz) to authenticated;
