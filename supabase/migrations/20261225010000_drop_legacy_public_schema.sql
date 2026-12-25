-- ============================================================================
-- Drop all legacy public-schema tables and trigger functions replaced by
-- stitchcraft_v2.
-- Storage buckets ('profile-images', 'maap-images') are intentionally kept.
-- ============================================================================

drop table if exists public.inventory_movements cascade;
drop table if exists public.sync_mutations cascade;
drop table if exists public.shop_memberships cascade;
drop table if exists public.action_logs cascade;
drop table if exists public.notifications cascade;
drop table if exists public.deliveries cascade;
drop table if exists public.machines cascade;
drop table if exists public.karigars cascade;
drop table if exists public.inventory cascade;
drop table if exists public.ledger_entries cascade;
drop table if exists public.transactions cascade;
drop table if exists public.payments cascade;
drop table if exists public.orders cascade;
drop table if exists public.measurements cascade;
drop table if exists public.customers cascade;
drop table if exists public.shops cascade;
drop table if exists public.users cascade;
drop table if exists public.app_records cascade;

drop function if exists public.touch_app_record() cascade;
drop function if exists public.touch_updated_at() cascade;
