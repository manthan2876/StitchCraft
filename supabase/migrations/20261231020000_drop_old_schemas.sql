-- DESTRUCTIVE: permanently removes all old tables and their data. Keeps stitchcraft_v3.
begin;

do $$ begin
  if to_regclass('stitchcraft_v3.shops') is null then
    raise exception 'stitchcraft_v3 is missing - nothing was deleted';
  end if;
end $$;

-- v2 tables, views, functions, triggers and policies
drop schema if exists stitchcraft_v2 cascade;
drop function if exists public.my_shop_id();

-- Older public tables (normally already removed by 20261225010000)
drop table if exists
  public.app_records, public.users, public.shops, public.customers, public.measurements,
  public.orders, public.payments, public.transactions, public.ledger_entries, public.inventory,
  public.karigars, public.machines, public.deliveries, public.notifications, public.action_logs,
  public.inventory_movements, public.sync_mutations, public.shop_memberships cascade;
drop function if exists public.touch_app_record(), public.touch_updated_at();

commit;
