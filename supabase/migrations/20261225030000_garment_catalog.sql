-- ============================================================================
-- Garment Catalog (Rate Card): lets each tailor configure garment types,
-- default stitching prices, required written measurement fields, and a
-- reference sample image.
-- ============================================================================

create table if not exists stitchcraft_v2.garment_catalog (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  name text not null check (length(btrim(name)) >= 1),
  default_price_paise bigint not null default 0 check (default_price_paise >= 0),
  measurement_fields jsonb not null default '[]'::jsonb,
  sample_image_path text,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id)
);

create index if not exists garment_catalog_shop_seq_idx
  on stitchcraft_v2.garment_catalog (shop_id, seq);

create unique index if not exists garment_catalog_active_name_idx
  on stitchcraft_v2.garment_catalog (shop_id, lower(name))
  where deleted_at is null;

drop trigger if exists garment_catalog_bump_seq on stitchcraft_v2.garment_catalog;
create trigger garment_catalog_bump_seq
before insert or update on stitchcraft_v2.garment_catalog
for each row execute function stitchcraft_v2.bump_seq();

alter table stitchcraft_v2.garment_catalog enable row level security;

grant select, insert, update, delete on stitchcraft_v2.garment_catalog to authenticated;
grant all on stitchcraft_v2.garment_catalog to service_role;

drop policy if exists garment_catalog_own on stitchcraft_v2.garment_catalog;
create policy garment_catalog_own on stitchcraft_v2.garment_catalog
for all to authenticated
using (shop_id = (select public.my_shop_id()))
with check (shop_id = (select public.my_shop_id()));
