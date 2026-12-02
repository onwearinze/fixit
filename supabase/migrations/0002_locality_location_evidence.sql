alter table public.locality_verification_requests
  add column if not exists latitude double precision,
  add column if not exists longitude double precision,
  add column if not exists accuracy_m double precision,
  add column if not exists location_captured_at timestamptz,
  add column if not exists location_result text not null default 'not_checked'
    check (location_result in ('not_checked','location_captured','state_match_unconfirmed','community_match','state_mismatch','unavailable')),
  add column if not exists verification_method text not null default 'manual'
    check (verification_method in ('manual','device_location','community_witness'));

alter table public.locality_verification_requests
  add constraint locality_location_latitude_range
    check (latitude is null or latitude between -90 and 90),
  add constraint locality_location_longitude_range
    check (longitude is null or longitude between -180 and 180),
  add constraint locality_location_accuracy_positive
    check (accuracy_m is null or accuracy_m > 0);

create index if not exists locality_requests_location_review_idx
  on public.locality_verification_requests(location_result, status, created_at desc);
