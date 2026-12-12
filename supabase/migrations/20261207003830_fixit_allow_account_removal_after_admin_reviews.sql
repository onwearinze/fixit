alter table public.govrep_applications drop constraint govrep_applications_reviewed_by_fkey;
alter table public.govrep_applications add constraint govrep_applications_reviewed_by_fkey foreign key (reviewed_by) references public.profiles(id) on delete set null;
