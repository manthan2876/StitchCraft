-- ============================================================================
-- Phase 0 Release-Readiness Migration:
-- 1. Idempotent payments (idempotency_key + updated record_payment_atomic RPC)
-- 2. Order cancellation advance resolution columns
-- 3. 30-day account deletion grace period columns on shops
-- 4. Expenses, notifications, and device_tokens tables with RLS & indexes
-- 5. Search & scale indexes
-- ============================================================================

-- 1. Idempotency key on payments
alter table stitchcraft_v2.payments
  add column if not exists idempotency_key text;

create unique index if not exists payments_shop_idempotency_key_idx
  on stitchcraft_v2.payments (shop_id, idempotency_key)
  where idempotency_key is not null;

-- Update record_payment_atomic to support idempotency keys & optional explicit id
create or replace function stitchcraft_v2.record_payment_atomic(
  p_shop_id uuid,
  p_order_id uuid,
  p_kind text,
  p_amount_paise bigint,
  p_method text default null,
  p_idempotency_key text default null,
  p_payment_id uuid default null,
  p_paid_at timestamptz default null
)
returns jsonb
language plpgsql
as $$
declare
  v_order stitchcraft_v2.orders%rowtype;
  v_existing stitchcraft_v2.payments%rowtype;
  v_paid bigint;
  v_new_paid bigint;
  v_payment stitchcraft_v2.payments%rowtype;
  v_idem text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
begin
  if p_kind not in ('advance', 'payment', 'refund') then
    raise exception 'INVALID_KIND: kind must be advance, payment, or refund';
  end if;
  if p_amount_paise is null or p_amount_paise <= 0 then
    raise exception 'INVALID_AMOUNT: amountPaise must be a positive integer';
  end if;

  -- Check idempotency key first before mutating balance
  if v_idem is not null then
    select * into v_existing
    from stitchcraft_v2.payments
    where shop_id = p_shop_id
      and idempotency_key = v_idem;

    if found then
      select * into v_order
      from stitchcraft_v2.orders
      where id = v_existing.order_id
        and shop_id = p_shop_id;

      select coalesce(sum(case when kind = 'refund' then -amount_paise else amount_paise end), 0)
      into v_paid
      from stitchcraft_v2.payments
      where shop_id = p_shop_id
        and order_id = v_existing.order_id;

      return jsonb_build_object(
        'payment', to_jsonb(v_existing),
        'balancePaise', greatest(0, coalesce(v_order.total_paise, 0) - v_paid),
        'idempotentReplay', true
      );
    end if;
  end if;

  -- Row lock prevents concurrent payments from racing past the balance
  select * into v_order
  from stitchcraft_v2.orders
  where id = p_order_id
    and shop_id = p_shop_id
    and deleted_at is null
  for update;

  if not found then
    raise exception 'ORDER_NOT_FOUND: Order not found';
  end if;

  select coalesce(sum(case when kind = 'refund' then -amount_paise else amount_paise end), 0)
  into v_paid
  from stitchcraft_v2.payments
  where shop_id = p_shop_id
    and order_id = p_order_id;

  if p_kind = 'refund' then
    if p_amount_paise > v_paid then
      raise exception 'REFUND_EXCEEDS_PAID: Refund exceeds amount already paid';
    end if;
    v_new_paid := v_paid - p_amount_paise;
  else
    v_new_paid := v_paid + p_amount_paise;
    if v_new_paid > v_order.total_paise then
      raise exception 'OVERPAYMENT: Payment exceeds the order balance';
    end if;
  end if;

  insert into stitchcraft_v2.payments (
    id, shop_id, order_id, kind, amount_paise, method, paid_at, idempotency_key
  )
  values (
    coalesce(p_payment_id, gen_random_uuid()),
    p_shop_id,
    p_order_id,
    p_kind,
    p_amount_paise,
    p_method,
    coalesce(p_paid_at, now()),
    v_idem
  )
  returning * into v_payment;

  return jsonb_build_object(
    'payment', to_jsonb(v_payment),
    'balancePaise', greatest(0, v_order.total_paise - v_new_paid),
    'idempotentReplay', false
  );
end;
$$;

grant execute on function stitchcraft_v2.record_payment_atomic(
  uuid, uuid, text, bigint, text, text, uuid, timestamptz
) to authenticated, service_role;

-- 2. Order cancellation advance resolution
alter table stitchcraft_v2.orders
  add column if not exists cancel_resolution text
    check (cancel_resolution is null or cancel_resolution in ('refund', 'forfeit', 'credit')),
  add column if not exists cancel_note text;

-- 3. 30-day account deletion grace period on shops
alter table stitchcraft_v2.shops
  add column if not exists deletion_requested_at timestamptz,
  add column if not exists purge_after_at timestamptz;

create index if not exists shops_purge_after_idx
  on stitchcraft_v2.shops (purge_after_at)
  where purge_after_at is not null;

-- 4. Expenses table (sync-enabled)
create table if not exists stitchcraft_v2.expenses (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  title text not null check (length(btrim(title)) >= 1),
  category text not null default 'general',
  amount_paise bigint not null check (amount_paise > 0),
  spent_on date not null default current_date,
  payment_method text default 'cash',
  notes text,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id)
);

create index if not exists expenses_shop_seq_idx
  on stitchcraft_v2.expenses (shop_id, seq);

create index if not exists expenses_shop_spent_on_idx
  on stitchcraft_v2.expenses (shop_id, spent_on desc)
  where deleted_at is null;

drop trigger if exists expenses_bump_seq on stitchcraft_v2.expenses;
create trigger expenses_bump_seq
before insert or update on stitchcraft_v2.expenses
for each row execute function stitchcraft_v2.bump_seq();

alter table stitchcraft_v2.expenses enable row level security;
grant select, insert, update, delete on stitchcraft_v2.expenses to authenticated;
grant all on stitchcraft_v2.expenses to service_role;

drop policy if exists expenses_own on stitchcraft_v2.expenses;
create policy expenses_own on stitchcraft_v2.expenses
for all to authenticated
using (shop_id = (select public.my_shop_id()))
with check (shop_id = (select public.my_shop_id()));

-- 5. Notifications table
create table if not exists stitchcraft_v2.notifications (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  title text not null,
  body text not null,
  type text not null default 'info',
  entity_type text,
  entity_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id)
);

create index if not exists notifications_shop_created_idx
  on stitchcraft_v2.notifications (shop_id, created_at desc)
  where deleted_at is null;

alter table stitchcraft_v2.notifications enable row level security;
grant select, insert, update, delete on stitchcraft_v2.notifications to authenticated;
grant all on stitchcraft_v2.notifications to service_role;

drop policy if exists notifications_own on stitchcraft_v2.notifications;
create policy notifications_own on stitchcraft_v2.notifications
for all to authenticated
using (shop_id = (select public.my_shop_id()))
with check (shop_id = (select public.my_shop_id()));

-- 6. Device push tokens table
create table if not exists stitchcraft_v2.device_tokens (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  token text not null,
  platform text not null default 'android' check (platform in ('android', 'ios', 'web')),
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, token)
);

create index if not exists device_tokens_shop_idx
  on stitchcraft_v2.device_tokens (shop_id);

alter table stitchcraft_v2.device_tokens enable row level security;
grant select, insert, update, delete on stitchcraft_v2.device_tokens to authenticated;
grant all on stitchcraft_v2.device_tokens to service_role;

drop policy if exists device_tokens_own on stitchcraft_v2.device_tokens;
create policy device_tokens_own on stitchcraft_v2.device_tokens
for all to authenticated
using (shop_id = (select public.my_shop_id()))
with check (shop_id = (select public.my_shop_id()));

-- 7. Scale & search indexes
create index if not exists orders_shop_created_desc_idx
  on stitchcraft_v2.orders (shop_id, created_at desc)
  where deleted_at is null;

create index if not exists payments_shop_paid_at_desc_idx
  on stitchcraft_v2.payments (shop_id, paid_at desc);

create index if not exists customers_shop_name_lower_idx
  on stitchcraft_v2.customers (shop_id, lower(name))
  where deleted_at is null;
