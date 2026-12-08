-- Live schema object found in production but absent from supabase_migrations.schema_migrations.
-- Retained outside supabase/migrations to avoid falsely claiming this is an applied migration.

-- Admin-managed public donation methods. Safe to apply once through the normal migration workflow.
create table if not exists public.donation_methods (
  id uuid primary key default gen_random_uuid(),
  method_type text not null check (method_type in ('crypto','bank','other')),
  title text not null check (length(trim(title)) between 2 and 100),
  coin_name text,
  network text,
  wallet_address text,
  bank_name text,
  account_name text,
  account_number text,
  instructions text,
  is_active boolean not null default false,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint donation_method_details_check check (
    (method_type = 'crypto' and coalesce(length(trim(coin_name)),0)>0 and coalesce(length(trim(network)),0)>0 and coalesce(length(trim(wallet_address)),0)>0)
    or (method_type = 'bank' and coalesce(length(trim(bank_name)),0)>0 and coalesce(length(trim(account_name)),0)>0 and coalesce(length(trim(account_number)),0)>0)
    or method_type = 'other'
  )
);
alter table public.donation_methods enable row level security;
grant select on public.donation_methods to anon, authenticated;
grant insert, update, delete on public.donation_methods to authenticated;
drop policy if exists donation_methods_public_active_read on public.donation_methods;
create policy donation_methods_public_active_read on public.donation_methods for select to anon, authenticated using (is_active = true);
drop policy if exists donation_methods_admin_manage on public.donation_methods;
create policy donation_methods_admin_manage on public.donation_methods for all to authenticated using (public.is_admin()) with check (public.is_admin());
