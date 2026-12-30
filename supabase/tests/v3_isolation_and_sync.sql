-- Cross-tenant isolation & atomic sync verification for stitchcraft_v3.
-- Run with psql against a test database that has 20261231010000 and 20261231030000 applied.
-- All changes roll back at the end.
begin;
set local search_path = stitchcraft_v3, public;

do $$
declare
  v_user_a uuid := gen_random_uuid();
  v_user_b uuid := gen_random_uuid();
  v_shop_a uuid;
  v_shop_b uuid;
  v_cust_a uuid := gen_random_uuid();
  v_cust_b uuid := gen_random_uuid();
  v_order_a uuid := gen_random_uuid();
  v_pay_a uuid := gen_random_uuid();
  v_garment_a uuid := gen_random_uuid();
  v_meas_a uuid := gen_random_uuid();
  v_mut_1 uuid := gen_random_uuid();
  v_mut_2 uuid := gen_random_uuid();
  v_mut_3 uuid := gen_random_uuid();
  v_mut_4 uuid := gen_random_uuid();
  v_mut_5 uuid := gen_random_uuid();
  v_res jsonb;
  v_res_replay jsonb;
  v_seq_1 bigint;
  v_seq_2 bigint;
  v_count int;
begin
  -- Create two auth users (requires service/postgres role in test DB).
  insert into auth.users (id, email) values (v_user_a, 'shopa-test@example.com');
  insert into auth.users (id, email) values (v_user_b, 'shopb-test@example.com');

  insert into shops (owner_id, name) values (v_user_a, 'Shop A') returning id into v_shop_a;
  insert into shops (owner_id, name) values (v_user_b, 'Shop B') returning id into v_shop_b;

  -- Act as Shop A
  perform set_config('request.jwt.claims', json_build_object('sub', v_user_a, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- 1. Create customer via atomic sync (client UUID)
  v_res := apply_sync_mutation(
    v_mut_1, 'customers', 'create', v_cust_a,
    jsonb_build_object('name', 'Asha Patel', 'phone', '9876543210')
  );
  assert v_res->>'status' = 'applied', 'Expected customer create applied';
  v_seq_1 := (v_res->'row'->>'seq')::bigint;

  -- 2. Create order with garment and advance payment via atomic sync
  v_res := apply_sync_mutation(
    v_mut_2, 'orders', 'create', v_order_a,
    jsonb_build_object(
      'customer_id', v_cust_a,
      'notes', 'Urgent blouse',
      'advance_paise', 50000,
      'advance_id', v_pay_a,
      'method', 'upi',
      'garments', jsonb_build_array(
        jsonb_build_object(
          'type_name', 'Blouse',
          'due_date', (today_ist() + 3)::text,
          'price_paise', 100000,
          'lining_paise', 20000
        )
      )
    )
  );
  assert v_res->>'status' = 'applied', 'Expected order create applied';
  v_seq_2 := (v_res->'row'->>'seq')::bigint;
  assert v_seq_2 > v_seq_1, 'Expected strictly increasing seq within shop';

  -- Fetch created garment id
  select id into v_garment_a from garments where order_id = v_order_a limit 1;

  -- 3. Alteration delta applied once; retrying same mutation_id MUST NOT double-count
  v_res := apply_sync_mutation(
    v_mut_3, 'garments', 'alteration', v_garment_a,
    jsonb_build_object('alteration_delta', 1)
  );
  assert (v_res->'row'->>'alteration_count')::int = 1, 'Expected alteration_count = 1';
  v_res_replay := apply_sync_mutation(
    v_mut_3, 'garments', 'alteration', v_garment_a,
    jsonb_build_object('alteration_delta', 1)
  );
  assert (v_res_replay->'row'->>'alteration_count')::int = 1, 'Retry must not double-count alteration_delta';

  -- 4. Order edit replay returns original success, NOT STALE_VERSION against itself
  v_res := apply_sync_mutation(
    v_mut_4, 'orders', 'update', v_order_a,
    jsonb_build_object('notes', 'Updated note'),
    1
  );
  assert v_res->>'status' = 'applied', 'Expected order update applied';
  v_res_replay := apply_sync_mutation(
    v_mut_4, 'orders', 'update', v_order_a,
    jsonb_build_object('notes', 'Updated note'),
    1
  );
  assert v_res_replay->>'status' = 'applied', 'Retry of order update must replay applied, not STALE_VERSION';

  -- 5. Measurements JSONB key-merge preserves untouched keys
  perform apply_sync_mutation(
    gen_random_uuid(), 'measurements', 'create', v_meas_a,
    jsonb_build_object('customer_id', v_cust_a, 'data', jsonb_build_object('chest', 36, 'length', 15))
  );
  v_res := apply_sync_mutation(
    v_mut_5, 'measurements', 'update', v_meas_a,
    jsonb_build_object('data', jsonb_build_object('waist', 30))
  );
  assert (v_res->'row'->'data'->>'chest')::int = 36, 'Key-merge must preserve chest';
  assert (v_res->'row'->'data'->>'length')::int = 15, 'Key-merge must preserve length';
  assert (v_res->'row'->'data'->>'waist')::int = 30, 'Key-merge must add waist';

  -- 6. Soft delete bumps seq so other devices receive tombstone
  v_seq_1 := (select max(seq) from customers where shop_id = v_shop_a);
  perform apply_sync_mutation(gen_random_uuid(), 'customers', 'delete', v_cust_a, '{}'::jsonb);
  v_seq_2 := (select seq from customers where id = v_cust_a);
  assert v_seq_2 > v_seq_1, 'Soft delete must advance seq';

  -- 7. Switch to Shop B: verify RLS + every SECURITY DEFINER RPC blocks access to Shop A
  perform set_config('request.jwt.claims', json_build_object('sub', v_user_b, 'role', 'authenticated')::text, true);

  select count(*) into v_count from customers where id = v_cust_a;
  assert v_count = 0, 'RLS must hide Shop A customers from Shop B';
  select count(*) into v_count from orders where id = v_order_a;
  assert v_count = 0, 'RLS must hide Shop A orders from Shop B';
  select count(*) into v_count from payments where id = v_pay_a;
  assert v_count = 0, 'RLS must hide Shop A payments from Shop B';
  select count(*) into v_count from order_balances where order_id = v_order_a;
  assert v_count = 0, 'order_balances view must hide Shop A from Shop B';

  -- Cross-tenant create_order using Shop A customer
  begin
    perform create_order(gen_random_uuid(), v_cust_a, jsonb_build_array(
      jsonb_build_object('type_name', 'Kurti', 'due_date', today_ist()::text, 'price_paise', 50000)
    ));
    assert false, 'Shop B must not create order for Shop A customer';
  exception when raise_exception then null;
  end;

  -- Cross-tenant add_payment on Shop A order
  begin
    perform add_payment(gen_random_uuid(), v_order_a, 'payment', 1000, 'cash');
    assert false, 'Shop B must not pay Shop A order';
  exception when raise_exception then null;
  end;

  -- Cross-tenant cancel_order on Shop A order
  begin
    perform cancel_order(v_order_a, 'forfeit');
    assert false, 'Shop B must not cancel Shop A order';
  exception when raise_exception then null;
  end;

  -- Cross-tenant delete_order on Shop A order
  perform delete_order(v_order_a);

  -- Cross-tenant apply_sync_mutation targeting Shop A garment & order
  begin
    perform apply_sync_mutation(gen_random_uuid(), 'garments', 'alteration', v_garment_a, jsonb_build_object('alteration_delta', 1));
    assert false, 'Shop B must not alter Shop A garment via apply_sync_mutation';
  exception when raise_exception then null;
  end;

  begin
    perform apply_sync_mutation(gen_random_uuid(), 'customers', 'create', v_cust_a, jsonb_build_object('name', 'Hijack'));
    assert false, 'Shop B must not hijack Shop A customer UUID';
  exception when raise_exception then null;
  end;

  -- Confirm Shop B can create its own customer cleanly
  v_res := apply_sync_mutation(
    gen_random_uuid(), 'customers', 'create', v_cust_b,
    jsonb_build_object('name', 'Meera Shah')
  );
  assert v_res->>'status' = 'applied', 'Shop B should create its own customer';

  raise notice 'ALL STITCHCRAFT V3 ISOLATION & ATOMIC SYNC ASSERTIONS PASSED';
end $$;

rollback;
