-- ============================================================================
-- Move cloth tag ownership to orders (orders.tag_no), mirror it onto each
-- order's garments for compatibility, and add orders.measurements_snapshot
-- so written measurements entered at booking time stay intact on the order.
-- ============================================================================

alter table stitchcraft_v2.orders
  add column if not exists tag_no int,
  add column if not exists measurements_snapshot jsonb;

-- 1. Backfill orders.tag_no from each order's earliest garment tag_no.
with order_first_tag as (
  select
    o.id as order_id,
    o.shop_id,
    o.created_at,
    (
      select g.tag_no
      from stitchcraft_v2.garments g
      where g.order_id = o.id
        and g.shop_id = o.shop_id
        and g.deleted_at is null
      order by g.created_at asc, g.id asc
      limit 1
    ) as first_tag_no
  from stitchcraft_v2.orders o
  where o.deleted_at is null
    and o.tag_no is null
)
update stitchcraft_v2.orders o
set tag_no = oft.first_tag_no
from order_first_tag oft
where o.id = oft.order_id
  and oft.first_tag_no is not null;

-- 2. Resolve any duplicate or missing orders.tag_no within each shop sequentially.
with max_per_shop as (
  select
    shop_id,
    coalesce(max(tag_no), 0) as max_tag
  from stitchcraft_v2.orders
  where deleted_at is null
  group by shop_id
),
ranked as (
  select
    o.id,
    o.shop_id,
    o.tag_no,
    row_number() over (
      partition by o.shop_id, o.tag_no
      order by o.created_at asc, o.id asc
    ) as dup_rank,
    coalesce(m.max_tag, 0) as max_tag
  from stitchcraft_v2.orders o
  left join max_per_shop m on m.shop_id = o.shop_id
  where o.deleted_at is null
),
to_reassign as (
  select
    id,
    max_tag + row_number() over (partition by shop_id order by id asc) as new_tag_no
  from ranked
  where tag_no is null or dup_rank > 1
)
update stitchcraft_v2.orders o
set tag_no = r.new_tag_no
from to_reassign r
where o.id = r.id;

-- 3. Drop the old per-garment unique tag index so multiple garments in the
--    same order can share the order's tag_no, then mirror orders.tag_no.
drop index if exists stitchcraft_v2.garments_active_tag_idx;

create index if not exists garments_shop_tag_no_idx
  on stitchcraft_v2.garments (shop_id, tag_no)
  where deleted_at is null;

update stitchcraft_v2.garments g
set tag_no = o.tag_no
from stitchcraft_v2.orders o
where g.order_id = o.id
  and g.shop_id = o.shop_id
  and g.deleted_at is null
  and o.deleted_at is null
  and o.tag_no is not null
  and g.tag_no is distinct from o.tag_no;

-- 4. Unique order tag per shop among non-deleted orders.
create unique index if not exists orders_shop_tag_no_unique_idx
  on stitchcraft_v2.orders (shop_id, tag_no)
  where deleted_at is null and tag_no is not null;

-- 5. Allocate the next sequential tag_no per shop from orders.
create or replace function stitchcraft_v2.next_free_tag_no(p_shop_id uuid, p_exclude int[] default '{}')
returns int
language sql
volatile
as $$
  with used as (
    select tag_no
    from stitchcraft_v2.orders
    where shop_id = p_shop_id
      and deleted_at is null
      and tag_no is not null
    union
    select unnest(coalesce(p_exclude, '{}'))
  )
  select coalesce(max(tag_no), 0) + 1
  from used;
$$;

-- 6. Replace create_order_atomic so each order receives one sequential tag_no
--    (mirrored to all its garments) and stores measurements_snapshot.
drop function if exists stitchcraft_v2.create_order_atomic(
  uuid, uuid, uuid, jsonb, date, text, jsonb, bigint, text, text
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
  p_measurements_snapshot jsonb default null
)
returns jsonb
language plpgsql
as $$
declare
  v_cached jsonb;
  v_customer_id uuid := p_customer_id;
  v_order_id uuid := coalesce(p_order_id, gen_random_uuid());
  v_order stitchcraft_v2.orders%rowtype;
  v_garment jsonb;
  v_garments jsonb := '[]'::jsonb;
  v_inserted_garment stitchcraft_v2.garments%rowtype;
  v_payment stitchcraft_v2.payments%rowtype;
  v_order_tag_no int;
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

  -- Lock shop row briefly so sequential order tag allocation is race-free
  perform 1 from stitchcraft_v2.shops where id = p_shop_id for update;

  if v_customer_id is null then
    if p_new_customer is null or length(btrim(coalesce(p_new_customer->>'name', ''))) < 2 then
      raise exception 'INVALID_CUSTOMER: customerId or newCustomer.name (>= 2 chars) is required';
    end if;

    insert into stitchcraft_v2.customers (shop_id, name, phone, email, notes)
    values (
      p_shop_id,
      btrim(p_new_customer->>'name'),
      nullif(btrim(coalesce(p_new_customer->>'phone', '')), ''),
      nullif(btrim(coalesce(p_new_customer->>'email', '')), ''),
      nullif(btrim(coalesce(p_new_customer->>'notes', '')), '')
    )
    returning id into v_customer_id;
  end if;

  -- Allocate a single tag_no for the entire order
  select coalesce(
    nullif((p_garments->0->>'tagNo')::int, 0),
    stitchcraft_v2.next_free_tag_no(p_shop_id)
  )
  into v_order_tag_no;

  insert into stitchcraft_v2.orders (
    id, shop_id, customer_id, ordered_on, total_paise, notes, tag_no, measurements_snapshot
  )
  values (
    v_order_id,
    p_shop_id,
    v_customer_id,
    coalesce(p_ordered_on, current_date),
    0,
    p_notes,
    v_order_tag_no,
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

grant execute on function stitchcraft_v2.next_free_tag_no(uuid, int[]) to authenticated, service_role;
grant execute on function stitchcraft_v2.create_order_atomic(uuid, uuid, uuid, jsonb, date, text, jsonb, bigint, text, text, jsonb) to authenticated, service_role;
