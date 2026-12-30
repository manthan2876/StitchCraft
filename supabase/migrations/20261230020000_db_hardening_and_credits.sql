-- Production fixes. Apply to staging first.
begin;

-- 1. Remove the old 5-argument payment function (it makes 5-argument calls ambiguous)
drop function if exists stitchcraft_v2.record_payment_atomic(uuid, uuid, text, bigint, text);

-- 2. Payment retries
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

  -- Same lock order as other writers (shop, then order). Taken before the
  -- replay check so two simultaneous retries are handled one after the other.
  perform 1 from stitchcraft_v2.shops where id = p_shop_id for update;

  -- Check idempotency key first before mutating balance
  if v_idem is not null then
    select * into v_existing
    from stitchcraft_v2.payments
    where shop_id = p_shop_id
      and idempotency_key = v_idem;

    if found then
      if v_existing.order_id <> p_order_id or v_existing.kind <> p_kind
         or v_existing.amount_paise <> p_amount_paise then
        raise exception 'IDEMPOTENCY_MISMATCH: Key already used for a different payment';
      end if;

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

-- 3. Order retries, customer address, India date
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
    -- Claim the key first. A concurrent retry waits here until the first
    -- request commits, then reads its saved response.
    insert into stitchcraft_v2.sync_mutations (shop_id, mutation_id, request_hash, response)
    values (p_shop_id, p_idempotency_key, 'create_order', null)
    on conflict (shop_id, mutation_id) do nothing;

    select response into v_cached
    from stitchcraft_v2.sync_mutations
    where shop_id = p_shop_id and mutation_id = p_idempotency_key
    for update;

    if v_cached is not null then
      return v_cached;
    end if;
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

    insert into stitchcraft_v2.customers (shop_id, household_id, name, phone, email, notes, address)
    values (
      p_shop_id,
      v_household_id,
      btrim(p_new_customer->>'name'),
      nullif(btrim(coalesce(p_new_customer->>'phone', '')), ''),
      nullif(btrim(coalesce(p_new_customer->>'email', '')), ''),
      nullif(btrim(coalesce(p_new_customer->>'notes', '')), ''),
      nullif(btrim(coalesce(p_new_customer->>'address', '')), '')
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
    coalesce(p_ordered_on, (now() at time zone 'Asia/Kolkata')::date),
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
      coalesce((v_garment->>'dueDate')::date, coalesce(p_ordered_on, (now() at time zone 'Asia/Kolkata')::date)),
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

alter table stitchcraft_v2.orders
  alter column ordered_on set default ((now() at time zone 'Asia/Kolkata')::date);
alter table stitchcraft_v2.expenses
  alter column spent_on set default ((now() at time zone 'Asia/Kolkata')::date);

-- 4. Payment rules for every insert path (RPC, sync, direct API)
create or replace function stitchcraft_v2.guard_payment_insert()
returns trigger language plpgsql as $$
declare
  v_order stitchcraft_v2.orders%rowtype;
  v_paid bigint;
begin
  perform 1 from stitchcraft_v2.shops where id = new.shop_id for update;

  -- A replayed row: let the unique constraint report the duplicate
  if exists (select 1 from stitchcraft_v2.payments
             where shop_id = new.shop_id
               and (id = new.id or idempotency_key = new.idempotency_key)) then
    return new;
  end if;

  select * into v_order from stitchcraft_v2.orders
  where shop_id = new.shop_id and id = new.order_id for update;
  if not found or v_order.deleted_at is not null then
    raise exception 'ORDER_NOT_FOUND: Order not found';
  end if;

  select coalesce(sum(case when kind = 'refund' then -amount_paise else amount_paise end), 0)
  into v_paid from stitchcraft_v2.payments
  where shop_id = new.shop_id and order_id = new.order_id;

  if new.kind = 'refund' then
    if new.amount_paise > v_paid then
      raise exception 'REFUND_EXCEEDS_PAID: Refund exceeds amount already paid';
    end if;
  elsif v_order.cancelled_at is not null then
    raise exception 'ORDER_CANCELLED: Only refunds are allowed on a cancelled order';
  elsif v_paid + new.amount_paise > v_order.total_paise then
    raise exception 'OVERPAYMENT: Payment exceeds the order balance';
  end if;

  if new.reverses_id is not null and not exists (
    select 1 from stitchcraft_v2.payments
    where shop_id = new.shop_id and id = new.reverses_id and order_id = new.order_id
  ) then
    raise exception 'INVALID_REVERSAL: Reversed payment must belong to the same order';
  end if;
  return new;
end;
$$;

drop trigger if exists payments_guard_insert on stitchcraft_v2.payments;
create trigger payments_guard_insert before insert on stitchcraft_v2.payments
for each row execute function stitchcraft_v2.guard_payment_insert();

-- 5. Allow alterations to reset ready/delivered garments to pending
create or replace function stitchcraft_v2.validate_garment_status_transition()
returns trigger language plpgsql as $$
begin
  if new.status = old.status then
    return new;
  end if;

  if not coalesce(case old.status
    when 'pending'   then new.status in ('stitching', 'ready', 'cancelled')
    when 'stitching' then new.status in ('pending', 'ready', 'delivered', 'cancelled')
    when 'ready'     then new.status in ('pending', 'stitching', 'delivered', 'cancelled')
    when 'delivered' then new.status in ('pending', 'stitching')
    else false
  end, false) then
    raise exception 'INVALID_STATUS_TRANSITION: Cannot move garment from % to %', old.status, new.status;
  end if;

  if new.status = 'delivered' then
    new.delivered_at := coalesce(new.delivered_at, now());
  elsif old.status = 'delivered' then
    new.delivered_at := null;
  end if;
  return new;
end;
$$;

-- 6. Order numbers: no truncation after 9999, no reuse after deletion
create or replace function stitchcraft_v2.next_order_number(p_shop_id uuid)
returns text language sql volatile as $$
  select 'ORD-' || lpad(n::text, greatest(4, length(n::text)), '0')
  from (
    select coalesce(max(substring(order_number from 5)::bigint), 0) + 1 as n
    from stitchcraft_v2.orders
    where shop_id = p_shop_id and order_number ~ '^ORD-[0-9]+$'
  ) s;
$$;

commit;
