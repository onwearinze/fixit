alter table public.needs
  drop constraint if exists needs_location_scope_consistency;

alter table public.needs
  add constraint needs_location_scope_consistency
  check (
    locality_scope = 'community'
    or (
      locality_scope = 'lga'
      and (
        community is null
        or report_mode = 'outside_verified_locality'
      )
    )
    or (
      locality_scope = 'state'
      and report_mode = 'outside_verified_locality'
      and community is not null
    )
  );
