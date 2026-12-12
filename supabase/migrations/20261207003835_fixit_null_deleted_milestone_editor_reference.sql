alter table public.need_milestones alter column updated_by drop not null;
alter table public.need_milestones drop constraint need_milestones_updated_by_fkey;
alter table public.need_milestones add constraint need_milestones_updated_by_fkey foreign key (updated_by) references public.profiles(id) on delete set null;
