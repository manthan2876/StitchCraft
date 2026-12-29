-- ============================================================================
-- Family-first Households model + sequential order_number per shop
-- Aligns stitchcraft_v2 with docs/StitchCraft mobile app build document.md
-- ============================================================================

-- 1. Create households table
create table if not exists stitchcraft_v2.households (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references stitchcraft_v2.shops(id) on delete cascade,
  family_name text not null check (length(btrim(family_name)) >= 2),
  phone text,
  address text,
  area text,
  version int not null default 1,
  seq bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id)
);

create index if not exists households_shop_phone_idx
  on stitchcraft_v2.households (shop_id, phone)
  where deleted_at is null;

create index if not exists households_shop_seq_idx
  on stitchcraft_v2.households (shop_id, seq);

drop trigger if exists households_bump_seq on stitchcraft_v2.households;
create trigger households_bump_seq
before insert or update on stitchcraft_v2.households
for each row execute function stitchcraft_v2.bump_seq();

alter table stitchcraft_v2.households enable row level security;

grant select, insert, update, delete on stitchcraft_v2.households to authenticated;
grant all on stitchcraft_v2.households to service_role;

drop policy if exists households_own on stitchcraft_v2.households;
create policy households_own on stitchcraft_v2.households
for all to authenticated
using (shop_id = (select public.my_shop_id()))
with check (shop_id = (select public.my_shop_id()));

-- 2. Link customers to households (member phone is optional per build doc)
alter table stitchcraft_v2.customers
  add column if not exists household_id uuid,
  alter column phone drop not null;

create index if not exists orders_shop_active_idx
  on stitchcraft_v2.orders (shop_id, ordered_on)
  where deleted_at is null and cancelled_at is null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'customers_household_fk'
      and conrelid = 'stitchcraft_v2.customers'::regclass
  ) then
    alter table stitchcraft_v2.customers
      add constraint customers_household_fk
      foreign key (shop_id, household_id)
      references stitchcraft_v2.households (shop_id, id);
  end if;
end $$;

create index if not exists customers_shop_household_idx
  on stitchcraft_v2.customers (shop_id, household_id)
  where deleted_at is null;

-- 3. Backfill households by grouping existing customers by (shop_id, phone)
--    Customers without a phone each get their own household.
with grouped as (
  select
    c.shop_id,
    nullif(btrim(coalesce(c.phone, '')), '') as norm_phone,
    case
      when nullif(btrim(coalesce(c.phone, '')), '') is not null
        then nullif(btrim(coalesce(c.phone, '')), '')
      else c.id::text
    end as group_key,
    (array_agg(c.name order by c.created_at asc, c.id asc))[1] as first_name,
    (array_agg(c.address order by c.created_at asc, c.id asc) filter (where c.address is not null))[1] as first_address
  from stitchcraft_v2.customers c
  where c.household_id is null
  group by
    c.shop_id,
    nullif(btrim(coalesce(c.phone, '')), ''),
    case
      when nullif(btrim(coalesce(c.phone, '')), '') is not null
        then nullif(btrim(coalesce(c.phone, '')), '')
      else c.id::text
    end
),
inserted as (
  insert into stitchcraft_v2.households (shop_id, family_name, phone, address)
  select
    g.shop_id,
    g.first_name,
    g.norm_phone,
    g.first_address
  from grouped g
  returning id, shop_id, phone
)
update stitchcraft_v2.customers c
set household_id = h.id
from stitchcraft_v2.households h
where c.household_id is null
  and c.shop_id = h.shop_id
  and (
    (nullif(btrim(coalesce(c.phone, '')), '') is not null
      and h.phone = nullif(btrim(coalesce(c.phone, '')), ''))
    or (nullif(btrim(coalesce(c.phone, '')), '') is null
      and h.phone is null
      and h.family_name = c.name)
  );

-- 4. Household balance view (single source of truth for family owed amount)
create or replace view stitchcraft_v2.household_balances
with (security_invoker = true) as
select
  h.shop_id,
  h.id as household_id,
  coalesce(sum(ob.total_paise), 0)::bigint as total_paise,
  coalesce(sum(ob.paid_paise), 0)::bigint as paid_paise,
  coalesce(sum(ob.balance_paise), 0)::bigint as balance_paise
from stitchcraft_v2.households h
left join stitchcraft_v2.customers c
  on c.shop_id = h.shop_id and c.household_id = h.id and c.deleted_at is null
left join stitchcraft_v2.orders o
  on o.shop_id = h.shop_id and o.customer_id = c.id and o.deleted_at is null and o.cancelled_at is null
left join stitchcraft_v2.order_balances ob
  on ob.shop_id = o.shop_id and ob.order_id = o.id
where h.deleted_at is null
group by h.shop_id, h.id;

grant select on stitchcraft_v2.household_balances to authenticated, service_role;

-- 5. Sequential order_number per shop (ORD-0001, ORD-0002, ...)
alter table stitchcraft_v2.orders
  add column if not exists order_number text;

with numbered as (
  select
    id,
    'ORD-' || lpad(
      row_number() over (partition by shop_id order by created_at asc, id asc)::text,
      4,
      '0'
    ) as gen_no
  from stitchcraft_v2.orders
  where order_number is null
)
update stitchcraft_v2.orders o
set order_number = n.gen_no
from numbered n
where o.id = n.id;

create unique index if not exists orders_shop_order_number_unique_idx
  on stitchcraft_v2.orders (shop_id, order_number)
  where deleted_at is null and order_number is not null;

create or replace function stitchcraft_v2.next_order_number(p_shop_id uuid)
returns text
language sql
volatile
as $$
  select 'ORD-' || lpad(
    (
      coalesce(
        max(
          case
            when order_number ~ '^ORD-[0-9]+$'
              then substring(order_number from 5)::int
            else 0
          end
        ),
        0
      ) + 1
    )::text,
    4,
    '0'
  )
  from stitchcraft_v2.orders
  where shop_id = p_shop_id
    and deleted_at is null;
$$;

grant execute on function stitchcraft_v2.next_order_number(uuid) to authenticated, service_role;

-- 6. Extend create_order_atomic to assign order_number
drop function if exists stitchcraft_v2.create_order_atomic(
  uuid, uuid, uuid, jsonb, date, text, jsonb, bigint, text, text, jsonb
);

create or replace function stitchcraft_v2.create_order_atomic(
  p_shop_id uuid,
  p_order_id uuid,
  p_customer_id uuid,
  p_new_customer jsonb,
  p_ordered_on date,
  p_notes text,
  p_garments jsonb,
  p_advance_paise bigint default 0,
  p_advance_method text default 'cash',
  p_idempotency_key text default null,
  p_measurements_snapshot jsonb default null,
  p_order_number text default null
)
returns jsonb
language plpgsql
as $$
declare
  v_cached jsonb;
  v_customer_id uuid := p_customer_id;
  v_household_id uuid;
  v_order_id uuid := coalesce(p_order_id, gen_random_uuid());
  v_order stitchcraft_v2.orders%rowtype;
  v_garment jsonb;
  v_garments jsonb := '[]'::jsonb;
  v_inserted_garment stitchcraft_v2.garments%rowtype;
  v_payment stitchcraft_v2.payments%rowtype;
  v_order_tag_no int;
  v_order_number text;
  v_total_paise bigint := 0;
  v_price bigint;
  v_lining bigint;
  v_balance bigint;
  v_result jsonb;
begin
  if p_idempotency_key is not null and length(btrim(p_idempotency_key)) > 0 then
    select response into v_cached
    from stitchcraft_v2.sync_mutations
    where shop_id = p_shop_id and mutation_id = p_idempotency_key;

    if v_cached is not null then
      return v_cached;
    end if;

    insert into stitchcraft_v2.sync_mutations (shop_id, mutation_id, request_hash, response)
    values (p_shop_id, p_idempotency_key, 'create_order', null)
    on conflict (shop_id, mutation_id) do nothing;
  end if;

  if jsonb_typeof(p_garments) <> 'array' or jsonb_array_length(p_garments) = 0 then
    raise exception 'GARMENTS_REQUIRED: An order must contain at least one garment';
  end if;

  -- Lock shop row briefly so sequential tag_no and order_number are race-free
  perform 1 from stitchcraft_v2.shops where id = p_shop_id for update;

  if v_customer_id is null then
    if p_new_customer is null or length(btrim(coalesce(p_new_customer->>'name', ''))) < 2 then
      raise exception 'INVALID_CUSTOMER: customerId or newCustomer.name (>= 2 chars) is required';
    end if;

    v_household_id := nullif(p_new_customer->>'householdId', '')::uuid;
    if v_household_id is null then
      insert into stitchcraft_v2.households (shop_id, family_name, phone, address, area)
      values (
        p_shop_id,
        btrim(p_new_customer->>'name'),
        nullif(btrim(coalesce(p_new_customer->>'phone', '')), ''),
        nullif(btrim(coalesce(p_new_customer->>'address', '')), ''),
        nullif(btrim(coalesce(p_new_customer->>'area', '')), '')
      )
      returning id into v_household_id;
    end if;

    insert into stitchcraft_v2.customers (shop_id, household_id, name, phone, email, notes)
    values (
      p_shop_id,
      v_household_id,
      btrim(p_new_customer->>'name'),
      nullif(btrim(coalesce(p_new_customer->>'phone', '')), ''),
      nullif(btrim(coalesce(p_new_customer->>'email', '')), ''),
      nullif(btrim(coalesce(p_new_customer->>'notes', '')), '')
    )
    returning id into v_customer_id;
  end if;

  select coalesce(
    nullif((p_garments->0->>'tagNo')::int, 0),
    stitchcraft_v2.next_free_tag_no(p_shop_id)
  )
  into v_order_tag_no;

  select coalesce(
    nullif(btrim(coalesce(p_order_number, '')), ''),
    stitchcraft_v2.next_order_number(p_shop_id)
  )
  into v_order_number;

  insert into stitchcraft_v2.orders (
    id, shop_id, customer_id, ordered_on, total_paise, notes, tag_no, order_number, measurements_snapshot
  )
  values (
    v_order_id,
    p_shop_id,
    v_customer_id,
    coalesce(p_ordered_on, current_date),
    0,
    p_notes,
    v_order_tag_no,
    v_order_number,
    p_measurements_snapshot
  )
  returning * into v_order;

  for v_garment in select * from jsonb_array_elements(p_garments)
  loop
    v_price := greatest(coalesce((v_garment->>'pricePaise')::bigint, 0), 0);
    v_lining := greatest(coalesce((v_garment->>'liningPaise')::bigint, 0), 0);

    insert into stitchcraft_v2.garments (
      id, shop_id, order_id, tag_no, garment_type, due_date, status, urgent,
      price_paise, lining_paise, has_sample, notes
    )
    values (
      coalesce(nullif(v_garment->>'id', '')::uuid, gen_random_uuid()),
      p_shop_id,
      v_order.id,
      v_order_tag_no,
      coalesce(nullif(btrim(v_garment->>'type'), ''), 'blouse'),
      coalesce((v_garment->>'dueDate')::date, coalesce(p_ordered_on, current_date)),
      coalesce(nullif(v_garment->>'status', ''), 'pending'),
      coalesce((v_garment->>'urgent')::boolean, false),
      v_price,
      v_lining,
      coalesce((v_garment->>'hasSample')::boolean, false),
      nullif(btrim(coalesce(v_garment->>'notes', '')), '')
    )
    returning * into v_inserted_garment;

    v_garments := v_garments || jsonb_build_array(to_jsonb(v_inserted_garment));
  end loop;

  v_total_paise := stitchcraft_v2.recalc_order_total(p_shop_id, v_order.id);
  select * into v_order from stitchcraft_v2.orders where id = v_order.id;

  if coalesce(p_advance_paise, 0) < 0 then
    raise exception 'INVALID_ADVANCE: advance cannot be negative';
  end if;

  if coalesce(p_advance_paise, 0) > v_total_paise then
    raise exception 'ADVANCE_EXCEEDS_TOTAL: advance cannot exceed order total';
  end if;

  if coalesce(p_advance_paise, 0) > 0 then
    insert into stitchcraft_v2.payments (shop_id, order_id, kind, amount_paise, method, paid_at)
    values (p_shop_id, v_order.id, 'advance', p_advance_paise, coalesce(nullif(p_advance_method, ''), 'cash'), now())
    returning * into v_payment;
  end if;

  v_balance := greatest(0, v_total_paise - coalesce(p_advance_paise, 0));

  v_result := jsonb_build_object(
    'order', to_jsonb(v_order),
    'garments', v_garments,
    'payment', case when v_payment.id is not null then to_jsonb(v_payment) else null end,
    'balancePaise', v_balance
  );

  if p_idempotency_key is not null and length(btrim(p_idempotency_key)) > 0 then
    update stitchcraft_v2.sync_mutations
    set response = v_result
    where shop_id = p_shop_id and mutation_id = p_idempotency_key;
  end if;

  return v_result;
end;
$$;

grant execute on function stitchcraft_v2.create_order_atomic(
  uuid, uuid, uuid, jsonb, date, text, jsonb, bigint, text, text, jsonb, text
) to authenticated, service_role;
