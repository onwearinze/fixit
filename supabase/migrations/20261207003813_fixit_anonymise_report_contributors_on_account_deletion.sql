alter table public.need_milestones alter column created_by drop not null;
alter table public.need_milestone_updates alter column created_by drop not null;

do $$ declare r record;
begin
  for r in
    select conrelid::regclass as tbl, conname from pg_constraint
    where contype='f'
      and conrelid in ('public.need_milestones'::regclass,'public.need_milestone_updates'::regclass)
      and confrelid='public.profiles'::regclass
      and pg_get_constraintdef(oid) like '%created_by%'
  loop execute format('alter table %s drop constraint %I', r.tbl, r.conname); end loop;
end $$;

alter table public.need_milestones add constraint need_milestones_created_by_fkey foreign key (created_by) references public.profiles(id) on delete set null;
alter table public.need_milestone_updates add constraint need_milestone_updates_created_by_fkey foreign key (created_by) references public.profiles(id) on delete set null;
