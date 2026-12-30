-- ============================================================================
-- DB Hardening & Credit Tracking Migration:
-- 1. IST (Asia/Kolkata) default dates for orders.ordered_on & expenses.spent_on
-- 2. orders.total_paise default 0 + orders_cancel_check constraint
-- 3. profiles.avatar_path column for persisted profile avatars
-- 4. Append-only payments guard + same-order reverses_id validation trigger
-- 5. customer_credits table so cancelled-order "credit" resolution is tracked
-- ============================================================================

-- 1. IST default dates (prevents yesterday's date between 00:00-05:30 IST)
alter table stitchcraft_v2.orders
  alter column ordered_on set default ((now() at time zone 'Asia/Kolkata')::date),
  alter column total_paise set default 0;

alter table stitchcraft_v2.expenses
  alter column spent_on set default ((now() at time zone 'Asia/Kolkata')::date);

-- 2. Ensure cancel_resolution is only set on cancelled orders
do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'orders_cancel_check'
      and connamespace = 'stitchcraft_v2'::regnamespace
  ) then
    alter table stitchcraft_v2.orders
      add constraint orders_cancel_check
      check (cancel_resolution is null or cancelled_at is not null);
  end if;
end;
$$;

-- 3. Persisted profile avatar path
alter table stitchcraft_v2.profiles
  add column if not exists avatar_path text;

-- 4. Payments integrity: same-order reverses_id + immutable financial columns
create or replace function stitchcraft_v2.validate_payment_reversal()
returns trigger
language plpgsql
as $$
declare
  v_target_order_id uuid;
begin
  if new.reverses_id is not null then
    select order_id into v_target_order_id
    from stitchcraft_v2.payments
    where id = new.reverses_id
      and shop_id = new.shop_id;

    if v_target_order_id is null then
      raise exception 'INVALID_REVERSAL: Referenced payment not found in this shop';
    end if;

    if v_target_order_id <> new.order_id then
      raise exception 'INVALID_REVERSAL: reverses_id must reference a payment on the same order';
    end if;
  end if;

  if tg_op = 'UPDATE' then
    if new.amount_paise <> old.amount_paise
       or new.kind <> old.kind
       or new.order_id <> old.order_id then
      raise exception 'IMMUTABLE_PAYMENT: Payment financial fields cannot be edited; record a refund instead';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists payments_validate_integrity on stitchcraft_v2.payments;
create trigger payments_validate_integrity
before insert or update on stitchcraft_v2.payments
for each row execute function stitchcraft_v2.validate_payment_reversal();

-- 5. Customer credits ledger (tracks advances kept as credit on cancelled orders)
create table if not exists stitchcraft_v2.customer_credits (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  customer_id uuid not null,
  source_order_id uuid,
  kind text not null check (kind in ('issued', 'applied', 'expired', 'refunded')),
  amount_paise bigint not null check (amount_paise > 0),
  notes text,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (shop_id, id),
  foreign key (shop_id, customer_id) references stitchcraft_v2.customers (shop_id, id),
  foreign key (shop_id, source_order_id) references stitchcraft_v2.orders (shop_id, id)
);

create index if not exists customer_credits_shop_customer_idx
  on stitchcraft_v2.customer_credits (shop_id, customer_id);

create index if not exists customer_credits_shop_seq_idx
  on stitchcraft_v2.customer_credits (shop_id, seq);

drop trigger if exists customer_credits_bump_seq on stitchcraft_v2.customer_credits;
create trigger customer_credits_bump_seq
before insert or update on stitchcraft_v2.customer_credits
for each row execute function stitchcraft_v2.bump_seq();

alter table stitchcraft_v2.customer_credits enable row level security;
grant select, insert, update on stitchcraft_v2.customer_credits to authenticated;
grant all on stitchcraft_v2.customer_credits to service_role;

drop policy if exists customer_credits_own on stitchcraft_v2.customer_credits;
create policy customer_credits_own on stitchcraft_v2.customer_credits
for all to authenticated
using (shop_id = (select public.my_shop_id()))
with check (shop_id = (select public.my_shop_id()));
