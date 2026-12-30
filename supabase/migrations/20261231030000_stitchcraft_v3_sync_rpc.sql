-- StitchCraft v3: atomic sync mutation RPC & JSONB key-merge support
-- Applies the domain change and records (shop_id, mutation_id) in sync_mutations
-- inside ONE database transaction so retries are always exact and never double-apply.
begin;
set local search_path = stitchcraft_v3;

-- Helper: remove listed keys from a jsonb object and merge patch keys on top.
create or replace function merge_jsonb_object(
  p_existing jsonb,
  p_patch jsonb,
  p_remove_keys text[] default null
) returns jsonb language plpgsql immutable as $$
declare
  v_result jsonb := coalesce(p_existing, '{}'::jsonb);
  v_key text;
begin
  if jsonb_typeof(v_result) <> 'object' then
    v_result := '{}'::jsonb;
  end if;
  if p_remove_keys is not null then
    foreach v_key in array p_remove_keys loop
      v_result := v_result - v_key;
    end loop;
  end if;
  if p_patch is not null and jsonb_typeof(p_patch) = 'object' then
    v_result := v_result || p_patch;
  end if;
  return v_result;
end $$;

-- Helper: extract text[] from a jsonb array field (returns null if absent/not array).
create or replace function jsonb_text_array(p_value jsonb)
returns text[] language sql immutable as $$
  select case
    when p_value is null or jsonb_typeof(p_value) <> 'array' then null
    else array(select jsonb_array_elements_text(p_value))
  end
$$;

-- Main atomic sync RPC.
-- Guarantees inside one transaction:
--   1. Locks the caller's shop row (serializes change_seq & mutation deduplication).
--   2. Replays stored sync_mutations.response verbatim if mutation_id already ran.
--   3. Enforces shop_id = v_shop on every target and foreign key row.
--   4. Uses LWW partial-field updates for ordinary records.
--   5. Uses JSONB key-merge for measurements.data and garments.measurements.
--   6. Uses base_version checks and garment_rules() for order/garment edits,
--      returning { status: 'stale', code, server_row } without mutating rows.
--   7. Uses atomic delta increment for garment alterations.
--   8. Records (v_shop, p_mutation_id, v_response) before returning.
create or replace function apply_sync_mutation(
  p_mutation_id uuid,
  p_entity_type text,
  p_operation text,
  p_entity_id uuid,
  p_payload jsonb default '{}'::jsonb,
  p_base_version int default null
) returns jsonb language plpgsql security definer set search_path = stitchcraft_v3 as $$
declare
  v_shop uuid;
  v_cached jsonb;
  v_payload jsonb := coalesce(p_payload, '{}'::jsonb);
  v_entity text := lower(btrim(coalesce(p_entity_type, '')));
  v_op text := lower(btrim(coalesce(p_operation, '')));
  v_response jsonb;
  v_row_json jsonb;
  v_shop_row shops;
  v_hh_row households;
  v_cust_row customers;
  v_gt_row garment_types;
  v_meas_row measurements;
  v_order_row orders;
  v_garment_row garments;
  v_payment_row payments;
  v_delta int;
  v_remove_keys text[];
begin
  if p_mutation_id is null then
    raise exception 'MUTATION_ID_REQUIRED';
  end if;

  -- Lock caller's shop row to serialize change_seq allocation and idempotency checks.
  select id into v_shop from shops where owner_id = auth.uid() for update;
  if v_shop is null then
    raise exception 'NO_SHOP';
  end if;

  -- Exact idempotency replay: if this mutation_id already committed for this shop,
  -- return its original outcome without touching any table.
  select response into v_cached
    from sync_mutations
   where shop_id = v_shop and mutation_id = p_mutation_id;
  if found and v_cached is not null then
    return v_cached;
  end if;

  -- Dispatch by entity type & operation.
  case v_entity
    -- ======================== SHOPS (LWW partial) ========================
    when 'shops' then
      if v_op <> 'update' then
        raise exception 'UNSUPPORTED_OPERATION: % on %', v_op, v_entity;
      end if;
      if p_entity_id is not null and p_entity_id <> v_shop then
        raise exception 'SHOP_FORBIDDEN';
      end if;
      update shops set
        owner_name = case when v_payload ? 'owner_name' then v_payload->>'owner_name' else owner_name end,
        language = case when v_payload ? 'language' then v_payload->>'language' else language end,
        name = case when v_payload ? 'name' then v_payload->>'name' else name end,
        phone = case when v_payload ? 'phone' then v_payload->>'phone' else phone end,
        address = case when v_payload ? 'address' then v_payload->>'address' else address end,
        upi_id = case when v_payload ? 'upi_id' then v_payload->>'upi_id' else upi_id end,
        logo_path = case when v_payload ? 'logo_path' then v_payload->>'logo_path' else logo_path end,
        daily_capacity = case when v_payload ? 'daily_capacity' then (v_payload->>'daily_capacity')::int else daily_capacity end,
        purge_after_at = case when v_payload ? 'purge_after_at' then (v_payload->>'purge_after_at')::timestamptz else purge_after_at end
      where id = v_shop
      returning * into v_shop_row;
      v_response := jsonb_build_object(
        'status', 'applied',
        'mutation_id', p_mutation_id,
        'entity_type', v_entity,
        'entity_id', v_shop,
        'row', to_jsonb(v_shop_row)
      );

    -- ======================== HOUSEHOLDS (client UUID + LWW partial) ========================
    when 'households' then
      if v_op = 'create' then
        if p_entity_id is null then raise exception 'ENTITY_ID_REQUIRED'; end if;
        select * into v_hh_row from households where id = p_entity_id;
        if found then
          if v_hh_row.shop_id <> v_shop then raise exception 'ID_CONFLICT'; end if;
        else
          insert into households (id, shop_id, family_name, phone, address, area)
          values (
            p_entity_id,
            v_shop,
            v_payload->>'family_name',
            v_payload->>'phone',
            v_payload->>'address',
            v_payload->>'area'
          )
          returning * into v_hh_row;
        end if;
      elsif v_op = 'update' then
        update households set
          family_name = case when v_payload ? 'family_name' then v_payload->>'family_name' else family_name end,
          phone = case when v_payload ? 'phone' then v_payload->>'phone' else phone end,
          address = case when v_payload ? 'address' then v_payload->>'address' else address end,
          area = case when v_payload ? 'area' then v_payload->>'area' else area end,
          deleted_at = case when v_payload ? 'deleted_at' then (v_payload->>'deleted_at')::timestamptz else deleted_at end
        where id = p_entity_id and shop_id = v_shop
        returning * into v_hh_row;
        if not found then raise exception 'HOUSEHOLD_NOT_FOUND'; end if;
      elsif v_op = 'delete' then
        update households set deleted_at = coalesce(deleted_at, now())
         where id = p_entity_id and shop_id = v_shop
        returning * into v_hh_row;
        if not found then raise exception 'HOUSEHOLD_NOT_FOUND'; end if;
      else
        raise exception 'UNSUPPORTED_OPERATION: % on %', v_op, v_entity;
      end if;
      v_response := jsonb_build_object(
        'status', 'applied',
        'mutation_id', p_mutation_id,
        'entity_type', v_entity,
        'entity_id', v_hh_row.id,
        'row', to_jsonb(v_hh_row)
      );

    -- ======================== CUSTOMERS (client UUID + LWW partial) ========================
    when 'customers' then
      if v_op = 'create' then
        if p_entity_id is null then raise exception 'ENTITY_ID_REQUIRED'; end if;
        select * into v_cust_row from customers where id = p_entity_id;
        if found then
          if v_cust_row.shop_id <> v_shop then raise exception 'ID_CONFLICT'; end if;
        else
          insert into customers (id, shop_id, household_id, name, phone, notes)
          values (
            p_entity_id,
            v_shop,
            nullif(v_payload->>'household_id', '')::uuid,
            v_payload->>'name',
            v_payload->>'phone',
            v_payload->>'notes'
          )
          returning * into v_cust_row;
        end if;
      elsif v_op = 'update' then
        update customers set
          household_id = case when v_payload ? 'household_id' then nullif(v_payload->>'household_id', '')::uuid else household_id end,
          name = case when v_payload ? 'name' then v_payload->>'name' else name end,
          phone = case when v_payload ? 'phone' then v_payload->>'phone' else phone end,
          notes = case when v_payload ? 'notes' then v_payload->>'notes' else notes end,
          deleted_at = case when v_payload ? 'deleted_at' then (v_payload->>'deleted_at')::timestamptz else deleted_at end
        where id = p_entity_id and shop_id = v_shop
        returning * into v_cust_row;
        if not found then raise exception 'CUSTOMER_NOT_FOUND'; end if;
      elsif v_op = 'delete' then
        update customers set deleted_at = coalesce(deleted_at, now())
         where id = p_entity_id and shop_id = v_shop
        returning * into v_cust_row;
        if not found then raise exception 'CUSTOMER_NOT_FOUND'; end if;
      else
        raise exception 'UNSUPPORTED_OPERATION: % on %', v_op, v_entity;
      end if;
      v_response := jsonb_build_object(
        'status', 'applied',
        'mutation_id', p_mutation_id,
        'entity_type', v_entity,
        'entity_id', v_cust_row.id,
        'row', to_jsonb(v_cust_row)
      );

    -- ======================== GARMENT TYPES (client UUID + LWW partial) ========================
    when 'garment_types' then
      if v_op = 'create' then
        if p_entity_id is null then raise exception 'ENTITY_ID_REQUIRED'; end if;
        select * into v_gt_row from garment_types where id = p_entity_id;
        if found then
          if v_gt_row.shop_id <> v_shop then raise exception 'ID_CONFLICT'; end if;
        else
          insert into garment_types (id, shop_id, name, default_price_paise, measurement_fields, sample_image_path)
          values (
            p_entity_id,
            v_shop,
            v_payload->>'name',
            coalesce((v_payload->>'default_price_paise')::bigint, 0),
            coalesce(v_payload->'measurement_fields', '[]'::jsonb),
            v_payload->>'sample_image_path'
          )
          returning * into v_gt_row;
        end if;
      elsif v_op = 'update' then
        update garment_types set
          name = case when v_payload ? 'name' then v_payload->>'name' else name end,
          default_price_paise = case when v_payload ? 'default_price_paise' then (v_payload->>'default_price_paise')::bigint else default_price_paise end,
          measurement_fields = case when v_payload ? 'measurement_fields' then v_payload->'measurement_fields' else measurement_fields end,
          sample_image_path = case when v_payload ? 'sample_image_path' then v_payload->>'sample_image_path' else sample_image_path end,
          deleted_at = case when v_payload ? 'deleted_at' then (v_payload->>'deleted_at')::timestamptz else deleted_at end
        where id = p_entity_id and shop_id = v_shop
        returning * into v_gt_row;
        if not found then raise exception 'GARMENT_TYPE_NOT_FOUND'; end if;
      elsif v_op = 'delete' then
        update garment_types set deleted_at = coalesce(deleted_at, now())
         where id = p_entity_id and shop_id = v_shop
        returning * into v_gt_row;
        if not found then raise exception 'GARMENT_TYPE_NOT_FOUND'; end if;
      else
        raise exception 'UNSUPPORTED_OPERATION: % on %', v_op, v_entity;
      end if;
      v_response := jsonb_build_object(
        'status', 'applied',
        'mutation_id', p_mutation_id,
        'entity_type', v_entity,
        'entity_id', v_gt_row.id,
        'row', to_jsonb(v_gt_row)
      );

    -- ======================== MEASUREMENTS (client UUID + JSONB key-merge) ========================
    when 'measurements' then
      if v_op = 'create' then
        if p_entity_id is null then raise exception 'ENTITY_ID_REQUIRED'; end if;
        select * into v_meas_row from measurements where id = p_entity_id;
        if found then
          if v_meas_row.shop_id <> v_shop then raise exception 'ID_CONFLICT'; end if;
        else
          insert into measurements (id, shop_id, customer_id, garment_type_id, data)
          values (
            p_entity_id,
            v_shop,
            (v_payload->>'customer_id')::uuid,
            nullif(v_payload->>'garment_type_id', '')::uuid,
            coalesce(v_payload->'data', '{}'::jsonb)
          )
          returning * into v_meas_row;
        end if;
      elsif v_op = 'update' then
        select * into v_meas_row from measurements where id = p_entity_id and shop_id = v_shop;
        if not found then raise exception 'MEASUREMENT_NOT_FOUND'; end if;
        v_remove_keys := jsonb_text_array(v_payload->'remove_keys');
        update measurements set
          garment_type_id = case when v_payload ? 'garment_type_id' then nullif(v_payload->>'garment_type_id', '')::uuid else garment_type_id end,
          data = case
            when v_payload ? 'data' or v_remove_keys is not null then
              merge_jsonb_object(data, v_payload->'data', v_remove_keys)
            else data
          end,
          deleted_at = case when v_payload ? 'deleted_at' then (v_payload->>'deleted_at')::timestamptz else deleted_at end
        where id = p_entity_id and shop_id = v_shop
        returning * into v_meas_row;
      elsif v_op = 'delete' then
        update measurements set deleted_at = coalesce(deleted_at, now())
         where id = p_entity_id and shop_id = v_shop
        returning * into v_meas_row;
        if not found then raise exception 'MEASUREMENT_NOT_FOUND'; end if;
      else
        raise exception 'UNSUPPORTED_OPERATION: % on %', v_op, v_entity;
      end if;
      v_response := jsonb_build_object(
        'status', 'applied',
        'mutation_id', p_mutation_id,
        'entity_type', v_entity,
        'entity_id', v_meas_row.id,
        'row', to_jsonb(v_meas_row)
      );

    -- ======================== ORDERS (client UUID + version check + RPCs) ========================
    when 'orders' then
      if v_op = 'create' then
        if p_entity_id is null then raise exception 'ENTITY_ID_REQUIRED'; end if;
        v_order_row := create_order(
          p_entity_id,
          (v_payload->>'customer_id')::uuid,
          coalesce(v_payload->'garments', '[]'::jsonb),
          v_payload->>'notes',
          nullif(v_payload->>'ordered_on', '')::date,
          coalesce((v_payload->>'advance_paise')::bigint, 0),
          nullif(v_payload->>'advance_id', '')::uuid,
          coalesce(nullif(v_payload->>'method', ''), 'cash')
        );
        v_response := jsonb_build_object(
          'status', 'applied',
          'mutation_id', p_mutation_id,
          'entity_type', v_entity,
          'entity_id', v_order_row.id,
          'row', to_jsonb(v_order_row)
        );
      elsif v_op = 'update' then
        select * into v_order_row from orders where id = p_entity_id and shop_id = v_shop and deleted_at is null;
        if not found then raise exception 'ORDER_NOT_FOUND'; end if;
        if p_base_version is not null and v_order_row.version <> p_base_version then
          v_response := jsonb_build_object(
            'status', 'stale',
            'code', 'STALE_VERSION',
            'message', 'This order changed, please review',
            'mutation_id', p_mutation_id,
            'entity_type', v_entity,
            'entity_id', p_entity_id,
            'server_row', to_jsonb(v_order_row)
          );
        else
          update orders set
            notes = case when v_payload ? 'notes' then v_payload->>'notes' else notes end,
            share_token_hash = case when v_payload ? 'share_token_hash' then v_payload->>'share_token_hash' else share_token_hash end,
            share_expires_at = case when v_payload ? 'share_expires_at' then (v_payload->>'share_expires_at')::timestamptz else share_expires_at end
          where id = p_entity_id and shop_id = v_shop
          returning * into v_order_row;
          v_response := jsonb_build_object(
            'status', 'applied',
            'mutation_id', p_mutation_id,
            'entity_type', v_entity,
            'entity_id', v_order_row.id,
            'row', to_jsonb(v_order_row)
          );
        end if;
      elsif v_op = 'cancel' then
        v_order_row := cancel_order(p_entity_id, v_payload->>'cancel_resolution');
        v_response := jsonb_build_object(
          'status', 'applied',
          'mutation_id', p_mutation_id,
          'entity_type', v_entity,
          'entity_id', v_order_row.id,
          'row', to_jsonb(v_order_row)
        );
      elsif v_op = 'delete' then
        perform delete_order(p_entity_id);
        select * into v_order_row from orders where id = p_entity_id and shop_id = v_shop;
        v_response := jsonb_build_object(
          'status', 'applied',
          'mutation_id', p_mutation_id,
          'entity_type', v_entity,
          'entity_id', p_entity_id,
          'row', case when v_order_row.id is not null then to_jsonb(v_order_row) else null end
        );
      else
        raise exception 'UNSUPPORTED_OPERATION: % on %', v_op, v_entity;
      end if;

    -- ======================== GARMENTS (client UUID + version check + key-merge + delta) ========================
    when 'garments' then
      if v_op = 'create' then
        if p_entity_id is null then raise exception 'ENTITY_ID_REQUIRED'; end if;
        select * into v_garment_row from garments where id = p_entity_id;
        if found then
          if v_garment_row.shop_id <> v_shop then raise exception 'ID_CONFLICT'; end if;
        else
          insert into garments (
            id, shop_id, order_id, garment_type_id, type_name, measurements,
            due_date, status, urgent, price_paise, lining_paise,
            cloth_photo_path, sample_photo_path, design_photo_path, notes
          ) values (
            p_entity_id,
            v_shop,
            (v_payload->>'order_id')::uuid,
            nullif(v_payload->>'garment_type_id', '')::uuid,
            v_payload->>'type_name',
            v_payload->'measurements',
            (v_payload->>'due_date')::date,
            coalesce(nullif(v_payload->>'status', ''), 'pending'),
            coalesce((v_payload->>'urgent')::boolean, false),
            coalesce((v_payload->>'price_paise')::bigint, 0),
            coalesce((v_payload->>'lining_paise')::bigint, 0),
            v_payload->>'cloth_photo_path',
            v_payload->>'sample_photo_path',
            v_payload->>'design_photo_path',
            v_payload->>'notes'
          )
          returning * into v_garment_row;
        end if;
        v_response := jsonb_build_object(
          'status', 'applied',
          'mutation_id', p_mutation_id,
          'entity_type', v_entity,
          'entity_id', v_garment_row.id,
          'row', to_jsonb(v_garment_row)
        );
      elsif v_op = 'update' then
        select * into v_garment_row from garments where id = p_entity_id and shop_id = v_shop;
        if not found then raise exception 'GARMENT_NOT_FOUND'; end if;
        if p_base_version is not null and v_garment_row.version <> p_base_version then
          v_response := jsonb_build_object(
            'status', 'stale',
            'code', 'STALE_VERSION',
            'message', 'This garment changed, please review',
            'mutation_id', p_mutation_id,
            'entity_type', v_entity,
            'entity_id', p_entity_id,
            'server_row', to_jsonb(v_garment_row)
          );
        else
          begin
            v_remove_keys := jsonb_text_array(v_payload->'remove_measurement_keys');
            update garments set
              garment_type_id = case when v_payload ? 'garment_type_id' then nullif(v_payload->>'garment_type_id', '')::uuid else garment_type_id end,
              type_name = case when v_payload ? 'type_name' then v_payload->>'type_name' else type_name end,
              measurements = case
                when v_payload ? 'measurements' or v_remove_keys is not null then
                  merge_jsonb_object(measurements, v_payload->'measurements', v_remove_keys)
                else measurements
              end,
              due_date = case when v_payload ? 'due_date' then (v_payload->>'due_date')::date else due_date end,
              status = case when v_payload ? 'status' then v_payload->>'status' else status end,
              urgent = case when v_payload ? 'urgent' then (v_payload->>'urgent')::boolean else urgent end,
              price_paise = case when v_payload ? 'price_paise' then (v_payload->>'price_paise')::bigint else price_paise end,
              lining_paise = case when v_payload ? 'lining_paise' then (v_payload->>'lining_paise')::bigint else lining_paise end,
              sample_returned_at = case when v_payload ? 'sample_returned_at' then (v_payload->>'sample_returned_at')::timestamptz else sample_returned_at end,
              cloth_photo_path = case when v_payload ? 'cloth_photo_path' then v_payload->>'cloth_photo_path' else cloth_photo_path end,
              sample_photo_path = case when v_payload ? 'sample_photo_path' then v_payload->>'sample_photo_path' else sample_photo_path end,
              design_photo_path = case when v_payload ? 'design_photo_path' then v_payload->>'design_photo_path' else design_photo_path end,
              notes = case when v_payload ? 'notes' then v_payload->>'notes' else notes end,
              deleted_at = case when v_payload ? 'deleted_at' then (v_payload->>'deleted_at')::timestamptz else deleted_at end
            where id = p_entity_id and shop_id = v_shop
            returning * into v_garment_row;
            v_response := jsonb_build_object(
              'status', 'applied',
              'mutation_id', p_mutation_id,
              'entity_type', v_entity,
              'entity_id', v_garment_row.id,
              'row', to_jsonb(v_garment_row)
            );
          exception when raise_exception then
            if sqlerrm like 'INVALID_STATUS_TRANSITION%' or sqlerrm = 'ORDER_CLOSED' then
              select * into v_garment_row from garments where id = p_entity_id and shop_id = v_shop;
              v_response := jsonb_build_object(
                'status', 'stale',
                'code', case when sqlerrm = 'ORDER_CLOSED' then 'ORDER_CLOSED' else 'INVALID_STATUS_TRANSITION' end,
                'message', sqlerrm,
                'mutation_id', p_mutation_id,
                'entity_type', v_entity,
                'entity_id', p_entity_id,
                'server_row', to_jsonb(v_garment_row)
              );
            else
              raise;
            end if;
          end;
        end if;
      elsif v_op = 'alteration' then
        v_delta := coalesce((v_payload->>'alteration_delta')::int, 1);
        if v_delta = 0 then raise exception 'INVALID_DELTA'; end if;
        select * into v_garment_row from garments where id = p_entity_id and shop_id = v_shop and deleted_at is null;
        if not found then raise exception 'GARMENT_NOT_FOUND'; end if;
        if v_garment_row.alteration_count + v_delta < 0 then
          raise exception 'INVALID_DELTA';
        end if;
        update garments set
          alteration_count = alteration_count + v_delta,
          status = case
            when v_payload ? 'status' then v_payload->>'status'
            when v_delta > 0 and status = 'delivered' then 'stitching'
            else status
          end,
          notes = case when v_payload ? 'notes' then v_payload->>'notes' else notes end
        where id = p_entity_id and shop_id = v_shop
        returning * into v_garment_row;
        v_response := jsonb_build_object(
          'status', 'applied',
          'mutation_id', p_mutation_id,
          'entity_type', v_entity,
          'entity_id', v_garment_row.id,
          'row', to_jsonb(v_garment_row)
        );
      elsif v_op = 'delete' then
        update garments set deleted_at = coalesce(deleted_at, now())
         where id = p_entity_id and shop_id = v_shop
        returning * into v_garment_row;
        if not found then raise exception 'GARMENT_NOT_FOUND'; end if;
        v_response := jsonb_build_object(
          'status', 'applied',
          'mutation_id', p_mutation_id,
          'entity_type', v_entity,
          'entity_id', v_garment_row.id,
          'row', to_jsonb(v_garment_row)
        );
      else
        raise exception 'UNSUPPORTED_OPERATION: % on %', v_op, v_entity;
      end if;

    -- ======================== PAYMENTS (append-only + idempotent RPC) ========================
    when 'payments' then
      if v_op <> 'create' then
        raise exception 'UNSUPPORTED_OPERATION: % on %', v_op, v_entity;
      end if;
      if p_entity_id is null then raise exception 'ENTITY_ID_REQUIRED'; end if;
      v_payment_row := add_payment(
        p_entity_id,
        (v_payload->>'order_id')::uuid,
        coalesce(nullif(v_payload->>'kind', ''), 'payment'),
        (v_payload->>'amount_paise')::bigint,
        coalesce(nullif(v_payload->>'method', ''), 'cash'),
        nullif(v_payload->>'paid_at', '')::timestamptz
      );
      v_response := jsonb_build_object(
        'status', 'applied',
        'mutation_id', p_mutation_id,
        'entity_type', v_entity,
        'entity_id', v_payment_row.id,
        'row', to_jsonb(v_payment_row)
      );

    else
      raise exception 'UNSUPPORTED_ENTITY: %', v_entity;
  end case;

  -- Record mutation outcome atomically in the same transaction.
  insert into sync_mutations (shop_id, mutation_id, response)
  values (v_shop, p_mutation_id, v_response);

  return v_response;
end $$;

-- Security grants
revoke execute on function merge_jsonb_object(jsonb, jsonb, text[]) from public;
revoke execute on function jsonb_text_array(jsonb) from public;
revoke execute on function apply_sync_mutation(uuid, text, text, uuid, jsonb, int) from public;
grant execute on function apply_sync_mutation(uuid, text, text, uuid, jsonb, int) to authenticated, service_role;

commit;
