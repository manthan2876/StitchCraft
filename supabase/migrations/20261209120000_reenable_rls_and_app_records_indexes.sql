-- ============================================================================
-- StitchCraft Production Supabase Hardening Migration
-- ============================================================================
-- 1. Re-enables Row Level Security (RLS) on public.app_records and all domain
--    tables so public anon/authenticated client keys cannot read or mutate rows
--    directly. The backend accesses PostgreSQL exclusively with the server-side
--    service_role key, which bypasses RLS.
-- 2. Adds targeted B-tree expression indexes on public.app_records matching
--    runtime queries in config/supabaseModel.js and middleware/authMiddleware.js.
-- 3. Aligns user role check constraint and private storage bucket bounds.

-- 1. Re-enable RLS on app_records and every domain table (no permissive public policies)
alter table if exists public.app_records enable row level security;

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'users', 'shops', 'customers', 'measurements', 'orders', 'payments',
    'transactions', 'ledger_entries', 'inventory', 'karigars', 'machines',
    'deliveries', 'notifications', 'action_logs', 'inventory_movements',
    'sync_mutations', 'shop_memberships'
  ]
  loop
    if to_regclass(format('public.%I', table_name)) is not null then
      execute format('alter table public.%I enable row level security', table_name);
    end if;
  end loop;
end;
$$;

-- 2. Runtime app_records indexes for SupabaseModel query pushdown
create index if not exists app_records_collection_shop_id_idx
  on public.app_records (collection, (document->>'shopId'))
  where (document->>'shopId') is not null;

create index if not exists app_records_collection_delegated_shop_idx
  on public.app_records (collection, (document->>'delegatedToShopId'))
  where (document->>'delegatedToShopId') is not null;

create index if not exists app_records_collection_order_id_idx
  on public.app_records (collection, (document->>'orderId'))
  where (document->>'orderId') is not null;

create index if not exists app_records_collection_phone_idx
  on public.app_records (collection, (document->>'phone'))
  where (document->>'phone') is not null;

create index if not exists app_records_collection_status_idx
  on public.app_records (collection, (document->>'status'))
  where (document->>'status') is not null;

create index if not exists app_records_users_supabase_id_idx
  on public.app_records ((document->>'supabaseId'))
  where collection = 'users' and (document->>'supabaseId') is not null;

create index if not exists app_records_users_email_idx
  on public.app_records (lower(document->>'email'))
  where collection = 'users' and (document->>'email') is not null;

-- 3. Align users role check constraint with tableValidators.js & permissions.js
alter table if exists public.users
  drop constraint if exists check_user_role_valid;
alter table if exists public.users
  add constraint check_user_role_valid
  check (
    (document->>'role') is null or
    (document->>'role') in ('owner', 'admin', 'manager', 'karigar', 'tailor', 'staff')
  );

-- 4. Enforce private storage buckets with 10MB file size and MIME restrictions
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  (
    'profile-images',
    'profile-images',
    false,
    10485760,
    array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'application/pdf']
  ),
  (
    'maap-images',
    'maap-images',
    false,
    10485760,
    array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'application/pdf']
  )
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;
