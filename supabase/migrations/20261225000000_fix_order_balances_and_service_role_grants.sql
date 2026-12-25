-- Fix inverted payment/refund sign in stitchcraft_v2.order_balances
-- and ensure service_role has access to stitchcraft_v2 objects.

create or replace view stitchcraft_v2.order_balances
with (security_invoker = true) as
select
  o.shop_id,
  o.id as order_id,
  o.total_paise,
  coalesce(sum(case when p.kind = 'refund' then -p.amount_paise else p.amount_paise end), 0) as paid_paise,
  o.total_paise - coalesce(sum(case when p.kind = 'refund' then -p.amount_paise else p.amount_paise end), 0) as balance_paise
from stitchcraft_v2.orders o
left join stitchcraft_v2.payments p
  on p.shop_id = o.shop_id and p.order_id = o.id
where o.deleted_at is null
group by o.shop_id, o.id, o.total_paise;

grant select on stitchcraft_v2.order_balances to authenticated;

grant usage on schema stitchcraft_v2 to service_role;
grant all on all tables in schema stitchcraft_v2 to service_role;
grant all on all sequences in schema stitchcraft_v2 to service_role;
alter default privileges in schema stitchcraft_v2 grant all on tables to service_role;
alter default privileges in schema stitchcraft_v2 grant all on sequences to service_role;
