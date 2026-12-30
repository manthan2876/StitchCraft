-- StitchCraft v3: clean 9-table schema (new schema, leaves stitchcraft_v2 untouched)
begin;
create schema stitchcraft_v3;
set local search_path = stitchcraft_v3;

create function today_ist() returns date language sql stable as
$$ select (now() at time zone 'Asia/Kolkata')::date $$;

-- ---------- tables ----------
create table shops (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references auth.users(id) on delete cascade,
  owner_name text,
  language text not null default 'gu' check (language in ('gu','en','hi')),
  name text not null check (length(btrim(name)) >= 1),
  phone text, address text, upi_id text, logo_path text,
  daily_capacity int not null default 3 check (daily_capacity > 0),
  last_order_no bigint not null default 0,
  change_seq bigint not null default 0,
  purge_after_at timestamptz,
  created_at timestamptz not null default now()
);

create table households (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  family_name text not null check (length(btrim(family_name)) >= 2),
  phone text, address text, area text,
  version int not null default 1, seq bigint not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id)
);

create table customers (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  household_id uuid,
  name text not null check (length(btrim(name)) >= 2),
  phone text, notes text,
  version int not null default 1, seq bigint not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id),
  foreign key (shop_id, household_id) references households (shop_id, id)
);

create table garment_types (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  name text not null check (length(btrim(name)) >= 1),
  default_price_paise bigint not null default 0 check (default_price_paise >= 0),
  measurement_fields jsonb not null default '[]' check (jsonb_typeof(measurement_fields) = 'array'),
  sample_image_path text,
  version int not null default 1, seq bigint not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id)
);
create unique index on garment_types (shop_id, lower(name)) where deleted_at is null;

create table measurements (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  customer_id uuid not null,
  garment_type_id uuid,
  data jsonb not null default '{}' check (jsonb_typeof(data) = 'object'),
  version int not null default 1, seq bigint not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id),
  foreign key (shop_id, customer_id) references customers (shop_id, id),
  foreign key (shop_id, garment_type_id) references garment_types (shop_id, id)
);

create table orders (
  id uuid primary key,                       -- created on the device, so retries are safe
  shop_id uuid not null references shops on delete cascade,
  customer_id uuid not null,
  order_no bigint not null,                  -- show as ORD-0001; also the cloth tag
  ordered_on date not null default today_ist(),
  notes text,
  cancelled_at timestamptz,
  cancel_resolution text check (cancel_resolution in ('refund','forfeit')),
  share_token_hash text unique,
  share_expires_at timestamptz,
  version int not null default 1, seq bigint not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id),
  unique (shop_id, order_no),
  check ((cancelled_at is null) = (cancel_resolution is null)),
  foreign key (shop_id, customer_id) references customers (shop_id, id)
);

create table garments (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  order_id uuid not null,
  garment_type_id uuid,
  type_name text not null,                   -- name at the time of booking
  measurements jsonb,                        -- snapshot for this garment
  due_date date not null,
  status text not null default 'pending'
    check (status in ('pending','stitching','ready','delivered','cancelled')),
  urgent boolean not null default false,
  price_paise bigint not null default 0 check (price_paise >= 0),
  lining_paise bigint not null default 0 check (lining_paise >= 0),
  alteration_count int not null default 0 check (alteration_count >= 0),
  sample_returned_at timestamptz, delivered_at timestamptz,
  cloth_photo_path text, sample_photo_path text, design_photo_path text,
  notes text,
  version int not null default 1, seq bigint not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (shop_id, id),
  foreign key (shop_id, order_id) references orders (shop_id, id),
  foreign key (shop_id, garment_type_id) references garment_types (shop_id, id)
);

create table payments (
  id uuid primary key,                       -- created on the device, so retries are safe
  shop_id uuid not null references shops on delete cascade,
  order_id uuid not null,
  kind text not null check (kind in ('payment','refund')),  -- an advance is the first payment
  amount_paise bigint not null check (amount_paise > 0),
  method text not null default 'cash' check (method in ('cash','upi','card','bank','other')),
  paid_at timestamptz not null default now(),
  version int not null default 1, seq bigint not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  foreign key (shop_id, order_id) references orders (shop_id, id)
);

create table sync_mutations (
  shop_id uuid not null references shops on delete cascade,
  mutation_id uuid not null,
  response jsonb,
  created_at timestamptz not null default now(),
  primary key (shop_id, mutation_id)
);

-- ---------- indexes ----------
do $$ declare t text; begin
  foreach t in array array['households','customers','garment_types','measurements','orders','garments','payments'] loop
    execute format('create index on stitchcraft_v3.%I (shop_id, seq)', t);
  end loop;
end $$;
create index on customers (shop_id, household_id);
create index on measurements (shop_id, customer_id);
create index on orders (shop_id, customer_id);
create index on garments (shop_id, order_id);
create index on garments (shop_id, due_date) where deleted_at is null and status in ('pending','stitching','ready');
create index on payments (shop_id, order_id);

-- ---------- functions and triggers ----------
create function my_shop_id() returns uuid language sql stable security definer set search_path = '' as
$$ select id from stitchcraft_v3.shops where owner_id = auth.uid() $$;

create function touch() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then new.version := old.version + 1; new.created_at := old.created_at;
  else new.version := 1; end if;
  update stitchcraft_v3.shops set change_seq = change_seq + 1
    where id = new.shop_id returning change_seq into new.seq;
  new.updated_at := now();
  return new;
end $$;

do $$ declare t text; begin
  foreach t in array array['households','customers','garment_types','measurements','orders','garments','payments'] loop
    execute format('create trigger z_touch before insert or update on stitchcraft_v3.%I for each row execute function stitchcraft_v3.touch()', t);
  end loop;
end $$;

create function garment_rules() returns trigger language plpgsql set search_path = stitchcraft_v3 as $$
begin
  if tg_op = 'INSERT' then
    if exists (select 1 from orders where id = new.order_id
               and (cancelled_at is not null or deleted_at is not null)) then
      raise exception 'ORDER_CLOSED';
    end if;
  elsif new.status <> old.status and not (case old.status
      when 'pending'   then new.status in ('stitching','ready','cancelled')
      when 'stitching' then new.status in ('pending','ready','delivered','cancelled')
      when 'ready'     then new.status in ('pending','stitching','delivered','cancelled')
      when 'delivered' then new.status in ('pending','stitching')
      else false end) then
    raise exception 'INVALID_STATUS_TRANSITION: % to %', old.status, new.status;
  end if;
  if new.status = 'delivered' then new.delivered_at := coalesce(new.delivered_at, now());
  else new.delivered_at := null; end if;
  return new;
end $$;
create trigger a_rules before insert or update on garments for each row execute function garment_rules();

-- ---------- balances (totals are never stored) ----------
create view order_balances with (security_invoker = true) as
select o.shop_id, o.id as order_id, c.household_id, o.customer_id,
  g.total as total_paise, p.paid as paid_paise,
  case when o.cancel_resolution = 'forfeit' then greatest(g.total - p.paid, 0)
       else g.total - p.paid end as balance_paise   -- negative = owed to customer
from orders o
join customers c on c.id = o.customer_id
cross join lateral (select coalesce(sum(price_paise + lining_paise), 0)::bigint as total
  from garments where order_id = o.id and shop_id = o.shop_id
  and deleted_at is null and status <> 'cancelled') g
cross join lateral (select coalesce(sum(case kind when 'refund' then -amount_paise else amount_paise end), 0)::bigint as paid
  from payments where order_id = o.id and shop_id = o.shop_id) p
where o.deleted_at is null;

-- ---------- the only ways to write orders and money ----------
create function add_payment(p_id uuid, p_order_id uuid, p_kind text, p_amount_paise bigint,
  p_method text default 'cash', p_paid_at timestamptz default null)
returns payments language plpgsql security definer set search_path = stitchcraft_v3 as $$
declare v_shop uuid; v_row payments; v_total bigint; v_paid bigint; v_cancelled timestamptz;
begin
  select id into v_shop from shops where owner_id = auth.uid() for update;
  if v_shop is null then raise exception 'NO_SHOP'; end if;

  select * into v_row from payments where id = p_id;
  if found then
    if v_row.shop_id <> v_shop or v_row.order_id <> p_order_id
       or v_row.kind <> p_kind or v_row.amount_paise <> p_amount_paise then
      raise exception 'IDEMPOTENCY_MISMATCH';
    end if;
    return v_row;
  end if;

  select cancelled_at into v_cancelled from orders
    where id = p_order_id and shop_id = v_shop and deleted_at is null;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  select total_paise, paid_paise into v_total, v_paid from order_balances
    where order_id = p_order_id and shop_id = v_shop;

  if p_kind = 'refund' and p_amount_paise > v_paid then raise exception 'REFUND_EXCEEDS_PAID'; end if;
  if p_kind = 'payment' and v_cancelled is not null then raise exception 'ORDER_CANCELLED'; end if;
  if p_kind = 'payment' and v_paid + p_amount_paise > v_total then raise exception 'OVERPAYMENT'; end if;

  insert into payments (id, shop_id, order_id, kind, amount_paise, method, paid_at)
  values (p_id, v_shop, p_order_id, p_kind, p_amount_paise, p_method, coalesce(p_paid_at, now()))
  returning * into v_row;
  return v_row;
end $$;

-- p_garments: [{type_name, due_date, price_paise, lining_paise, garment_type_id, measurements, urgent, notes}]
create function create_order(p_order_id uuid, p_customer_id uuid, p_garments jsonb,
  p_notes text default null, p_ordered_on date default null,
  p_advance_paise bigint default 0, p_advance_id uuid default null, p_method text default 'cash')
returns orders language plpgsql security definer set search_path = stitchcraft_v3 as $$
declare v_shop uuid; v_order orders; v_no bigint;
begin
  select id into v_shop from shops where owner_id = auth.uid() for update;
  if v_shop is null then raise exception 'NO_SHOP'; end if;

  select * into v_order from orders where id = p_order_id;
  if found then
    if v_order.shop_id <> v_shop then raise exception 'ORDER_NOT_FOUND'; end if;
    return v_order;                                   -- retry: nothing new is created
  end if;

  if coalesce(jsonb_array_length(p_garments), 0) = 0 then raise exception 'GARMENTS_REQUIRED'; end if;
  if not exists (select 1 from customers where id = p_customer_id and shop_id = v_shop and deleted_at is null) then
    raise exception 'CUSTOMER_NOT_FOUND';
  end if;

  update shops set last_order_no = last_order_no + 1 where id = v_shop returning last_order_no into v_no;
  insert into orders (id, shop_id, customer_id, order_no, ordered_on, notes)
  values (p_order_id, v_shop, p_customer_id, v_no, coalesce(p_ordered_on, today_ist()), p_notes)
  returning * into v_order;

  insert into garments (shop_id, order_id, type_name, due_date, price_paise, lining_paise,
                        garment_type_id, measurements, urgent, notes)
  select v_shop, p_order_id, x.type_name, x.due_date, coalesce(x.price_paise, 0), coalesce(x.lining_paise, 0),
         x.garment_type_id, x.measurements, coalesce(x.urgent, false), x.notes
  from jsonb_to_recordset(p_garments) as x(type_name text, due_date date, price_paise bigint,
       lining_paise bigint, garment_type_id uuid, measurements jsonb, urgent boolean, notes text);

  if p_advance_paise > 0 then
    perform add_payment(coalesce(p_advance_id, gen_random_uuid()), p_order_id, 'payment', p_advance_paise, p_method);
  end if;
  return v_order;
end $$;

create function cancel_order(p_order_id uuid, p_resolution text)
returns orders language plpgsql security definer set search_path = stitchcraft_v3 as $$
declare v_shop uuid; v_order orders;
begin
  select id into v_shop from shops where owner_id = auth.uid() for update;
  select * into v_order from orders where id = p_order_id and shop_id = v_shop and deleted_at is null;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.cancelled_at is not null then return v_order; end if;
  if p_resolution is null or p_resolution not in ('refund','forfeit') then raise exception 'RESOLUTION_REQUIRED'; end if;
  update garments set status = 'cancelled' where order_id = p_order_id and status not in ('delivered','cancelled');
  update orders set cancelled_at = now(), cancel_resolution = p_resolution
    where id = p_order_id returning * into v_order;
  return v_order;
end $$;

create function delete_order(p_order_id uuid) returns void
language plpgsql security definer set search_path = stitchcraft_v3 as $$
declare v_shop uuid;
begin
  select id into v_shop from shops where owner_id = auth.uid() for update;
  if exists (select 1 from order_balances where order_id = p_order_id and shop_id = v_shop and paid_paise > 0) then
    raise exception 'ORDER_HAS_MONEY: refund first, or cancel instead';
  end if;
  update orders set deleted_at = now() where id = p_order_id and shop_id = v_shop and deleted_at is null;
  if found then
    update garments set deleted_at = now() where order_id = p_order_id and deleted_at is null;
  end if;
end $$;

-- ---------- security ----------
do $$ declare t text; begin
  foreach t in array array['shops','households','customers','garment_types','measurements','orders','garments','payments','sync_mutations'] loop
    execute format('alter table stitchcraft_v3.%I enable row level security', t);
    if t = 'shops' then
      create policy own on stitchcraft_v3.shops to authenticated
        using (owner_id = auth.uid()) with check (owner_id = auth.uid());
    else
      execute format('create policy own on stitchcraft_v3.%I to authenticated using (shop_id = stitchcraft_v3.my_shop_id()) with check (shop_id = stitchcraft_v3.my_shop_id())', t);
    end if;
  end loop;
end $$;

revoke execute on all functions in schema stitchcraft_v3 from public;
grant usage on schema stitchcraft_v3 to authenticated, service_role;
grant all on all tables in schema stitchcraft_v3 to service_role;
grant execute on all functions in schema stitchcraft_v3 to authenticated, service_role;
grant select on all tables in schema stitchcraft_v3 to authenticated;
-- no DELETE anywhere (soft delete only); no direct insert of orders or payments
grant insert (id, owner_id, owner_name, language, name, phone, address, upi_id, logo_path, daily_capacity),
      update (owner_name, language, name, phone, address, upi_id, logo_path, daily_capacity, purge_after_at) on shops to authenticated;
grant insert, update on households, customers, garment_types, measurements, sync_mutations to authenticated;
grant update (notes, share_token_hash, share_expires_at) on orders to authenticated;
grant insert, update (garment_type_id, type_name, measurements, due_date, status, urgent, price_paise, lining_paise,
  alteration_count, sample_returned_at, cloth_photo_path, sample_photo_path, design_photo_path, notes, deleted_at)
  on garments to authenticated;
commit;
