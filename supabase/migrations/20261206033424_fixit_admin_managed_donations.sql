-- Reconstructed from the live Supabase schema for project ebfjtsswpxlgciozllsg.
-- This records the current production definition; it is not claimed to be the original
-- historical SQL text that was used when this migration was first applied.

create table if not exists public.donations (
  id uuid primary key default gen_random_uuid(),
  intervention_id uuid references public.interventions(id),
  donor_id uuid references public.profiles(id) on delete set null,
  donor_name text,
  amount_ngn numeric(16,2) not null check (amount_ngn > 0),
  payment_reference text unique,
  payment_status text not null default 'pending'
    check (payment_status in ('pending', 'confirmed', 'failed', 'refunded')),
  is_anonymous boolean not null default false,
  created_at timestamptz not null default now()
);

create unique index if not exists donations_payment_reference_key
  on public.donations using btree (payment_reference);

alter table public.donations enable row level security;

drop policy if exists "public read confirmed donations only" on public.donations;
create policy "public read confirmed donations only"
  on public.donations
  for select
  to anon, authenticated
  using (payment_status = 'confirmed' and is_anonymous = false);

drop policy if exists "staff manage donations" on public.donations;
create policy "staff manage donations"
  on public.donations
  for all
  to authenticated
  using (public.is_staff())
  with check (public.is_staff());
