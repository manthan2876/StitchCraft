-- ============================================================================
-- Enforce remaining relational integrity & foreign-key indexes inside
-- stitchcraft_v2 so the full entity graph is connected and indexed.
-- Runs after 20261225010000_drop_legacy_public_schema.sql.
-- ============================================================================

-- 1. Ensure every existing shop owner has a matching profile row before
--    linking shops.owner_id -> stitchcraft_v2.profiles(id).
insert into stitchcraft_v2.profiles (id, display_name, language)
select s.owner_id, s.name, 'gu'
from stitchcraft_v2.shops s
left join stitchcraft_v2.profiles p on p.id = s.owner_id
where p.id is null
on conflict (id) do nothing;

-- 2. Link shops.owner_id -> stitchcraft_v2.profiles(id)
do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'shops_owner_profile_fkey'
      and connamespace = 'stitchcraft_v2'::regnamespace
  ) then
    alter table stitchcraft_v2.shops
      add constraint shops_owner_profile_fkey
      foreign key (owner_id)
      references stitchcraft_v2.profiles (id)
      on delete cascade
      deferrable initially deferred;
  end if;
end;
$$;

-- 3. Self-referencing tenant-scoped FK for payment reversals
do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'payments_reverses_fkey'
      and connamespace = 'stitchcraft_v2'::regnamespace
  ) then
    alter table stitchcraft_v2.payments
      add constraint payments_reverses_fkey
      foreign key (shop_id, reverses_id)
      references stitchcraft_v2.payments (shop_id, id)
      on delete restrict;
  end if;

  if not exists (
    select 1
    from pg_constraint
    where conname = 'payments_no_self_reverse'
      and connamespace = 'stitchcraft_v2'::regnamespace
  ) then
    alter table stitchcraft_v2.payments
      add constraint payments_no_self_reverse
      check (reverses_id is null or reverses_id <> id);
  end if;
end;
$$;

-- 4. Ensure supporting indexes exist for all composite foreign keys
create index if not exists measurements_shop_customer_idx
  on stitchcraft_v2.measurements (shop_id, customer_id);

create index if not exists garment_photos_shop_garment_idx
  on stitchcraft_v2.garment_photos (shop_id, garment_id);

create index if not exists share_links_shop_order_idx
  on stitchcraft_v2.share_links (shop_id, order_id);

create index if not exists payments_shop_reverses_idx
  on stitchcraft_v2.payments (shop_id, reverses_id)
  where reverses_id is not null;

create index if not exists garments_shop_order_idx
  on stitchcraft_v2.garments (shop_id, order_id);

create index if not exists orders_shop_customer_idx
  on stitchcraft_v2.orders (shop_id, customer_id);

create index if not exists payments_shop_order_idx
  on stitchcraft_v2.payments (shop_id, order_id);
