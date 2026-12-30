-- Add dedicated per-garment notes column so garment notes/fabric details are stored
-- separately from order-level notes (stitchcraft_v2.orders.notes).
alter table stitchcraft_v2.garments
  add column if not exists notes text;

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
      price_paise, lining_paise, has_sample, notes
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
