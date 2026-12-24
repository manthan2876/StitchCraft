-- StitchCraft v2 Garment Schema Migration
-- Run this in Supabase Dashboard → SQL Editor
-- This creates stitchcraft_v2 schema with RLS, policies, triggers, and views.
-- Idempotent: safe to run multiple times.

create schema if not exists stitchcraft_v2;

create table if not exists stitchcraft_v2.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  language text not null default 'gu' check (language in ('gu', 'en', 'hi')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists stitchcraft_v2.shops (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references auth.users(id) on delete cascade,
  name text not null,
  phone text,
  address text,
  upi_id text,
  daily_capacity int not null default 3 check (daily_capacity > 0),
  logo_path text,
  change_seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists stitchcraft_v2.customers (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  name text not null check (length(btrim(name)) >= 2),
  phone text not null,
  email text,
  notes text,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  legacy_id text,
  unique (shop_id, id)
);

create table if not exists stitchcraft_v2.orders (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  customer_id uuid not null,
  ordered_on date not null default current_date,
  total_paise bigint not null check (total_paise >= 0),
  notes text,
  cancelled_at timestamptz,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  legacy_id text,
  unique (shop_id, id),
  foreign key (shop_id, customer_id) references stitchcraft_v2.customers (shop_id, id)
);

create table if not exists stitchcraft_v2.garments (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  order_id uuid not null,
  tag_no int not null check (tag_no > 0),
  garment_type text not null,
  due_date date not null,
  status text not null default 'pending' check (status in ('pending', 'stitching', 'ready', 'delivered', 'cancelled')),
  urgent boolean not null default false,
  price_paise bigint not null default 0 check (price_paise >= 0),
  lining_paise bigint not null default 0 check (lining_paise >= 0),
  alteration_count int not null default 0 check (alteration_count >= 0),
  has_sample boolean not null default false,
  sample_returned_at timestamptz,
  delivered_at timestamptz,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  legacy_id text,
  unique (shop_id, id),
  foreign key (shop_id, order_id) references stitchcraft_v2.orders (shop_id, id)
);

create table if not exists stitchcraft_v2.measurements (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  customer_id uuid not null,
  garment_type text not null,
  values jsonb not null default '{}'::jsonb,
  taken_on date,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  legacy_id text,
  unique (shop_id, id),
  foreign key (shop_id, customer_id) references stitchcraft_v2.customers (shop_id, id)
);

create table if not exists stitchcraft_v2.garment_photos (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  garment_id uuid not null,
  kind text not null check (kind in ('cloth', 'sample', 'design')),
  storage_path text not null,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  legacy_id text,
  unique (shop_id, id),
  foreign key (shop_id, garment_id) references stitchcraft_v2.garments (shop_id, id)
);

create table if not exists stitchcraft_v2.payments (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  order_id uuid not null,
  kind text not null check (kind in ('advance', 'payment', 'refund')),
  amount_paise bigint not null check (amount_paise > 0),
  method text,
  paid_at timestamptz not null default now(),
  reverses_id uuid,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (shop_id, id),
  foreign key (shop_id, order_id) references stitchcraft_v2.orders (shop_id, id)
);

create table if not exists stitchcraft_v2.share_links (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  order_id uuid not null,
  token_hash text not null unique,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (shop_id, id),
  foreign key (shop_id, order_id) references stitchcraft_v2.orders (shop_id, id)
);

create table if not exists stitchcraft_v2.sync_mutations (
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  mutation_id text not null,
  request_hash text,
  response jsonb,
  created_at timestamptz not null default now(),
  primary key (shop_id, mutation_id)
);

create unique index if not exists garments_active_tag_idx
  on stitchcraft_v2.garments (shop_id, tag_no)
  where status not in ('delivered', 'cancelled') and deleted_at is null;

create index if not exists garments_open_due_idx
  on stitchcraft_v2.garments (shop_id, due_date)
  where status in ('pending', 'stitching') and deleted_at is null;

create index if not exists garments_shop_order_idx
  on stitchcraft_v2.garments (shop_id, order_id);

create index if not exists customers_shop_phone_idx
  on stitchcraft_v2.customers (shop_id, phone);

create index if not exists orders_shop_customer_idx
  on stitchcraft_v2.orders (shop_id, customer_id);

create index if not exists payments_shop_order_idx
  on stitchcraft_v2.payments (shop_id, order_id);

create index if not exists customers_shop_seq_idx
  on stitchcraft_v2.customers (shop_id, seq);

create index if not exists orders_shop_seq_idx
  on stitchcraft_v2.orders (shop_id, seq);

create index if not exists garments_shop_seq_idx
  on stitchcraft_v2.garments (shop_id, seq);

create index if not exists measurements_shop_seq_idx
  on stitchcraft_v2.measurements (shop_id, seq);

create index if not exists garment_photos_shop_seq_idx
  on stitchcraft_v2.garment_photos (shop_id, seq);

create index if not exists payments_shop_seq_idx
  on stitchcraft_v2.payments (shop_id, seq);

create index if not exists share_links_shop_seq_idx
  on stitchcraft_v2.share_links (shop_id, seq);

create or replace view stitchcraft_v2.order_balances
with (security_invoker = true) as
select
  o.shop_id,
  o.id as order_id,
  o.total_paise,
  coalesce(sum(case when p.kind = 'refund' then p.amount_paise else -p.amount_paise end), 0) as paid_paise,
  o.total_paise - coalesce(sum(case when p.kind = 'refund' then p.amount_paise else -p.amount_paise end), 0) as balance_paise
from stitchcraft_v2.orders o
left join stitchcraft_v2.payments p
  on p.shop_id = o.shop_id and p.order_id = o.id
where o.deleted_at is null
group by o.shop_id, o.id, o.total_paise;

grant select on stitchcraft_v2.order_balances to authenticated;
grant update on stitchcraft_v2.sync_mutations to authenticated;

create or replace function public.my_shop_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select id from stitchcraft_v2.shops where owner_id = (select auth.uid()) limit 1
$$;

create or replace function stitchcraft_v2.bump_seq()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    new.version := 1;
  else
    new.version := old.version + 1;
  end if;
  update stitchcraft_v2.shops set change_seq = change_seq + 1 where id = new.shop_id;
  select change_seq into new.seq from stitchcraft_v2.shops where id = new.shop_id;
  new.updated_at := now();
  return new;
end;
$$;

do $$
begin
  if not exists (select 1 from pg_trigger where tgname = 'customers_bump_seq') then
    create trigger customers_bump_seq before insert or update on stitchcraft_v2.customers
    for each row execute function stitchcraft_v2.bump_seq();
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_trigger where tgname = 'orders_bump_seq') then
    create trigger orders_bump_seq before insert or update on stitchcraft_v2.orders
    for each row execute function stitchcraft_v2.bump_seq();
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_trigger where tgname = 'garments_bump_seq') then
    create trigger garments_bump_seq before insert or update on stitchcraft_v2.garments
    for each row execute function stitchcraft_v2.bump_seq();
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_trigger where tgname = 'measurements_bump_seq') then
    create trigger measurements_bump_seq before insert or update on stitchcraft_v2.measurements
    for each row execute function stitchcraft_v2.bump_seq();
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_trigger where tgname = 'garment_photos_bump_seq') then
    create trigger garment_photos_bump_seq before insert or update on stitchcraft_v2.garment_photos
    for each row execute function stitchcraft_v2.bump_seq();
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_trigger where tgname = 'payments_bump_seq') then
    create trigger payments_bump_seq before insert or update on stitchcraft_v2.payments
    for each row execute function stitchcraft_v2.bump_seq();
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_trigger where tgname = 'share_links_bump_seq') then
    create trigger share_links_bump_seq before insert or update on stitchcraft_v2.share_links
    for each row execute function stitchcraft_v2.bump_seq();
  end if;
end $$;

alter table stitchcraft_v2.profiles enable row level security;
alter table stitchcraft_v2.shops enable row level security;
alter table stitchcraft_v2.customers enable row level security;
alter table stitchcraft_v2.orders enable row level security;
alter table stitchcraft_v2.garments enable row level security;
alter table stitchcraft_v2.measurements enable row level security;
alter table stitchcraft_v2.garment_photos enable row level security;
alter table stitchcraft_v2.payments enable row level security;
alter table stitchcraft_v2.share_links enable row level security;
alter table stitchcraft_v2.sync_mutations enable row level security;

grant usage on schema stitchcraft_v2 to authenticated;

grant select, insert, update on stitchcraft_v2.profiles to authenticated;
grant select, insert, update on stitchcraft_v2.shops to authenticated;
grant select, insert, update, delete on stitchcraft_v2.customers to authenticated;
grant select, insert, update, delete on stitchcraft_v2.orders to authenticated;
grant select, insert, update, delete on stitchcraft_v2.garments to authenticated;
grant select, insert, update, delete on stitchcraft_v2.measurements to authenticated;
grant select, insert, update, delete on stitchcraft_v2.garment_photos to authenticated;
grant select, insert on stitchcraft_v2.payments to authenticated;
grant select, insert, update, delete on stitchcraft_v2.share_links to authenticated;
grant select, insert on stitchcraft_v2.sync_mutations to authenticated;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'profiles_own' and polrelid = 'stitchcraft_v2.profiles'::regclass) then
    create policy profiles_own on stitchcraft_v2.profiles
    for all to authenticated
    using (id = (select auth.uid()))
    with check (id = (select auth.uid()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'shops_own' and polrelid = 'stitchcraft_v2.shops'::regclass) then
    create policy shops_own on stitchcraft_v2.shops
    for all to authenticated
    using (owner_id = (select auth.uid()))
    with check (owner_id = (select auth.uid()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'customers_own' and polrelid = 'stitchcraft_v2.customers'::regclass) then
    create policy customers_own on stitchcraft_v2.customers
    for all to authenticated
    using (shop_id = (select public.my_shop_id()))
    with check (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'orders_own' and polrelid = 'stitchcraft_v2.orders'::regclass) then
    create policy orders_own on stitchcraft_v2.orders
    for all to authenticated
    using (shop_id = (select public.my_shop_id()))
    with check (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'garments_own' and polrelid = 'stitchcraft_v2.garments'::regclass) then
    create policy garments_own on stitchcraft_v2.garments
    for all to authenticated
    using (shop_id = (select public.my_shop_id()))
    with check (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'measurements_own' and polrelid = 'stitchcraft_v2.measurements'::regclass) then
    create policy measurements_own on stitchcraft_v2.measurements
    for all to authenticated
    using (shop_id = (select public.my_shop_id()))
    with check (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'garment_photos_own' and polrelid = 'stitchcraft_v2.garment_photos'::regclass) then
    create policy garment_photos_own on stitchcraft_v2.garment_photos
    for all to authenticated
    using (shop_id = (select public.my_shop_id()))
    with check (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'payments_select_insert' and polrelid = 'stitchcraft_v2.payments'::regclass) then
    create policy payments_select_insert on stitchcraft_v2.payments
    for select to authenticated
    using (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'payments_insert' and polrelid = 'stitchcraft_v2.payments'::regclass) then
    create policy payments_insert on stitchcraft_v2.payments
    for insert to authenticated
    with check (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'share_links_own' and polrelid = 'stitchcraft_v2.share_links'::regclass) then
    create policy share_links_own on stitchcraft_v2.share_links
    for all to authenticated
    using (shop_id = (select public.my_shop_id()))
    with check (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'sync_mutations_select_insert' and polrelid = 'stitchcraft_v2.sync_mutations'::regclass) then
    create policy sync_mutations_select_insert on stitchcraft_v2.sync_mutations
    for select to authenticated
    using (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'sync_mutations_insert' and polrelid = 'stitchcraft_v2.sync_mutations'::regclass) then
    create policy sync_mutations_insert on stitchcraft_v2.sync_mutations
    for insert to authenticated
    with check (shop_id = (select public.my_shop_id()));
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_policy where polname = 'sync_mutations_update' and polrelid = 'stitchcraft_v2.sync_mutations'::regclass) then
    create policy sync_mutations_update on stitchcraft_v2.sync_mutations
    for update to authenticated
    using (shop_id = (select public.my_shop_id()))
    with check (shop_id = (select public.my_shop_id()));
  end if;
end $$;
