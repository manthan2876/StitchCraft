-- ============================================================================
-- Atomic order creation, atomic payment recording (prevents race overshoot),
-- lowest-free cloth tag allocation, optional customer phone, and server-side
-- order total recalculation.
-- ============================================================================

-- 1. Allow customer phone to be optional (name alone is sufficient)
alter table stitchcraft_v2.customers
  alter column phone drop not null;

-- 2. Helper: lowest free active tag_no for a shop (keeps cloth tags short: 1, 2, 3...)
create or replace function stitchcraft_v2.next_free_tag_no(p_shop_id uuid, p_exclude int[] default '{}')
returns int
language sql
volatile
as $$
  with used as (
    select tag_no
    from stitchcraft_v2.garments
    where shop_id = p_shop_id
      and status not in ('delivered', 'cancelled')
      and deleted_at is null
    union
    select unnest(coalesce(p_exclude, '{}'))
  )
  select candidate
  from generate_series(1, (select coalesce(max(tag_no), 0) + 1 from used)) as candidate
  where candidate not in (select tag_no from used)
  order by candidate asc
  limit 1;
$$;

-- 3. Trigger: keep orders.total_paise synced with non-deleted, non-cancelled garments
create or replace function stitchcraft_v2.recalc_order_total(p_shop_id uuid, p_order_id uuid)
returns bigint
language plpgsql
as $$
declare
  v_total bigint;
begin
  select coalesce(sum(g.price_paise + g.lining_paise), 0)
  into v_total
  from stitchcraft_v2.garments g
  where g.shop_id = p_shop_id
    and g.order_id = p_order_id
    and g.deleted_at is null
    and g.status <> 'cancelled';

  update stitchcraft_v2.orders
  set total_paise = v_total
  where id = p_order_id
    and shop_id = p_shop_id;

  return v_total;
end;
$$;

create or replace function stitchcraft_v2.garments_recalc_order_total_trg()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'DELETE' then
    perform stitchcraft_v2.recalc_order_total(old.shop_id, old.order_id);
    return old;
  end if;
  perform stitchcraft_v2.recalc_order_total(new.shop_id, new.order_id);
  return new;
end;
$$;

drop trigger if exists garments_recalc_order_total on stitchcraft_v2.garments;
create trigger garments_recalc_order_total
after insert or update of price_paise, lining_paise, status, deleted_at or delete
on stitchcraft_v2.garments
for each row
execute function stitchcraft_v2.garments_recalc_order_total_trg();

-- 4. Atomic order creation RPC (order + garments + optional advance + optional new customer + idempotency)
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
  p_idempotency_key text default null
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
  v_tag_no int;
  v_assigned_tags int[] := '{}';
  v_total_paise bigint := 0;
  v_price bigint;
  v_lining bigint;
  v_balance bigint;
  v_result jsonb;
begin
  -- Serialize idempotent retries per shop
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

  -- Lock shop row briefly so tag allocation is race-free
  perform 1 from stitchcraft_v2.shops where id = p_shop_id for update;

  -- Optional inline customer creation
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

  -- Insert order shell with total 0; trigger computes exact server-side total as garments are added
  insert into stitchcraft_v2.orders (id, shop_id, customer_id, ordered_on, total_paise, notes)
  values (v_order_id, p_shop_id, v_customer_id, coalesce(p_ordered_on, current_date), 0, p_notes)
  returning * into v_order;

  for v_garment in select * from jsonb_array_elements(p_garments)
  loop
    v_price := greatest(coalesce((v_garment->>'pricePaise')::bigint, 0), 0);
    v_lining := greatest(coalesce((v_garment->>'liningPaise')::bigint, 0), 0);

    if (v_garment->>'tagNo') is not null and (v_garment->>'tagNo')::int > 0 then
      v_tag_no := (v_garment->>'tagNo')::int;
    else
      v_tag_no := stitchcraft_v2.next_free_tag_no(p_shop_id, v_assigned_tags);
    end if;
    v_assigned_tags := array_append(v_assigned_tags, v_tag_no);

    insert into stitchcraft_v2.garments (
      id, shop_id, order_id, tag_no, garment_type, due_date, status, urgent,
      price_paise, lining_paise, has_sample
    )
    values (
      coalesce(nullif(v_garment->>'id', '')::uuid, gen_random_uuid()),
      p_shop_id,
      v_order.id,
      v_tag_no,
      coalesce(nullif(btrim(v_garment->>'type'), ''), 'blouse'),
      coalesce((v_garment->>'dueDate')::date, coalesce(p_ordered_on, current_date)),
      coalesce(nullif(v_garment->>'status', ''), 'pending'),
      coalesce((v_garment->>'urgent')::boolean, false),
      v_price,
      v_lining,
      coalesce((v_garment->>'hasSample')::boolean, false)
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

-- 5. Atomic payment recording RPC (locks order row so concurrent requests cannot overshoot)
create or replace function stitchcraft_v2.record_payment_atomic(
  p_shop_id uuid,
  p_order_id uuid,
  p_kind text,
  p_amount_paise bigint,
  p_method text default null
)
returns jsonb
language plpgsql
as $$
declare
  v_order stitchcraft_v2.orders%rowtype;
  v_paid bigint;
  v_new_paid bigint;
  v_payment stitchcraft_v2.payments%rowtype;
begin
  if p_kind not in ('advance', 'payment', 'refund') then
    raise exception 'INVALID_KIND: kind must be advance, payment, or refund';
  end if;
  if p_amount_paise is null or p_amount_paise <= 0 then
    raise exception 'INVALID_AMOUNT: amountPaise must be a positive integer';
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

  insert into stitchcraft_v2.payments (shop_id, order_id, kind, amount_paise, method, paid_at)
  values (p_shop_id, p_order_id, p_kind, p_amount_paise, p_method, now())
  returning * into v_payment;

  return jsonb_build_object(
    'payment', to_jsonb(v_payment),
    'balancePaise', greatest(0, v_order.total_paise - v_new_paid)
  );
end;
$$;

grant execute on function stitchcraft_v2.next_free_tag_no(uuid, int[]) to authenticated, service_role;
grant execute on function stitchcraft_v2.recalc_order_total(uuid, uuid) to authenticated, service_role;
grant execute on function stitchcraft_v2.create_order_atomic(uuid, uuid, uuid, jsonb, date, text, jsonb, bigint, text, text) to authenticated, service_role;
grant execute on function stitchcraft_v2.record_payment_atomic(uuid, uuid, text, bigint, text) to authenticated, service_role;
