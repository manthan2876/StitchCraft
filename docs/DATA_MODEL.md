# Data Model & Schema Reference

StitchCraft persists data in Supabase PostgreSQL. The backend currently writes through a document adapter (`config/supabaseModel.js`) into a centralized `app_records` table. Typed domain tables exist for reporting and a future relational migration. Row Level Security (RLS) is enabled on all tables; the backend connects exclusively with the server-side `service_role` key (bypasses RLS).

## Primary document store — `public.app_records`

| Column | Type | Notes |
|---|---|---|
| `collection` | text, not null | logical collection name |
| `source_id` | text, not null | record id within collection |
| `document` | jsonb, not null default `'{}'` | full record payload |
| `created_at` | timestamptz, not null default now() | |
| `updated_at` | timestamptz, not null default now() | touch trigger |
| PK | (`collection`, `source_id`) | |

Indexes: `app_records_collection_idx` (collection), `app_records_document_gin_idx` (GIN on document), plus runtime expression indexes for pushdown: `(collection, document->>'shopId')`, `(collection, document->>'delegatedToShopId')`, `(collection, document->>'orderId')`, `(collection, document->>'phone')`, `(collection, document->>'status')`, `(document->>'supabaseId')` where collection=`users`, `lower(document->>'email')` where collection=`users`.

## Typed domain tables

Each has `id text PK`, `shop_id text`, `document jsonb`, `created_at`, `updated_at`, `touch_updated_at` trigger, `shop_id` index, GIN document index, and RLS enabled:

- `users` — plus `supabase_id uuid unique`, `email text`
- `shops` — plus `owner_id text`
- `customers`
- `measurements` — plus `customer_id text`
- `orders` — plus `customer_id`, `karigar_id`, `machine_id`
- `payments` — plus `order_id`
- `transactions` — plus `order_id`, `payment_id`
- `ledger_entries`
- `inventory`
- `karigars`
- `machines`
- `deliveries` — plus `order_id`
- `notifications` — plus `user_id`
- `action_logs` — plus `user_id`, `order_id`

Additional tables referenced in the RLS hardening migration: `inventory_movements`, `sync_mutations`, `shop_memberships`.

## Storage buckets

- `profile-images` — private, 10 MB limit, MIME: jpeg/png/webp/heic/pdf
- `maap-images` — private, 10 MB limit, MIME: jpeg/png/webp/heic/pdf

Signed URLs generated via backend `/api/upload`.

## Collections & logical schema (derived from validators + models)

| Collection | Key fields | Notes |
|---|---|---|
| `users` | name, email, role, shopId, supabaseId, status, isActive | roles: owner/admin/manager/karigar/tailor/staff |
| `shops` | shopName, phone, address, upiId, gstin, invoicePrefix, logoUrl, ownerId | upiId must contain `@` (5–50); gstin exactly 15 chars |
| `customers` | shopId, name, phone, email | phone 10–15 digits; name ≥2 |
| `orders` | shopId, customerName, apparelType, items[], price, deliveryDate, status, needsAster, asterQuantity, asterSellingPrice, measurementsSnapshot, assignedKarigar, assignedMachine | statuses: Incoming→Measuring→Cutting→Stitching→Checking→Ready→Delivered→Cancelled |
| `payments` | shopId, orderId, totalAmount, paidAmount, balanceAmount, status (Pending/Partial/Paid) | never updated directly |
| `transactions` | shopId, orderId, amount, type (Payment/Refund), paymentType | immutable payment ledger |
| `ledger_entries` | shopId, amount, category | khata income/expense journal |
| `inventory` | shopId, itemName, itemType, quantity, minQuantity, costPerUnit, unit | itemType: Lining/Fabric/Thread/Accessories/Other; unit: meters/pieces/rolls/yards/packs |
| `karigars` | shopId, name, phone, specialization, status | specialization: Stitching/Cutting/Embroidery/Measurements/General |
| `machines` | shopId, name, type, status | status: Working/Under Maintenance/Broken |
| `deliveries` | shopId, orderId, status (Pending/Delivered/Cancelled) | |
| `notifications` | shopId, user_id, message, type | |
| `measurements` | shopId, customerId, shirt{}, pant{} | dims 0–150 inches |
| `action_logs` | shopId, user_id, order_id | audit trail for order status changes |

## Auto-generated IDs

- Orders: `ORD-` + 8 hex chars (`ORD-XXXXXXXX`)
- Customers: `CUST-` + 8 hex chars (`CUST-XXXXXXXX`)
- Other records: UUID primary keys (`_id` / `id`)

## Relationships

- `orders.shopId` → `shops.id` (tenant boundary)
- `orders.customer_id` → `customers.id`
- `orders.karigar_id` → `karigars.id`
- `orders.machine_id` → `machines.id`
- `payments.order_id` → `orders.id`
- `transactions.order_id` → `orders.id`; `transactions.payment_id` → `payments.id`
- `measurements.customer_id` → `customers.id`
- `deliveries.order_id` → `orders.id`
- `users.shop_id` → `shops.id`; membership via `shopId` / `shop_memberships`

## Validation rules (server)

Enforced by `utils/tableValidators.js` at write time (and by `middleware/validationMiddleware.js` at request time):

- `users`: name ≥2; email ≤254 + RFC pattern; role ∈ {owner, admin, manager, staff, karigar}
- `shops`: shopName ≥2; phone 10–15 digits; upiId contains `@` (5–50); gstin = 15 chars
- `customers`: shopId required; name ≥2; phone required, 10–15 digits; email ≤254
- `orders`: shopId required; customerName ≥2; price ≥0; status ∈ allowed list; deliveryDate valid date; asterQuantity/asterSellingPrice ≥0; items[].price ≥0, items[].quantity > 0
- `payments`: shopId, orderId required; amounts ≥0; status ∈ {Pending, Partial, Paid}
- `transactions`: shopId, orderId required; amount > 0; type ∈ {Payment, Refund}; paymentType ∈ {Cash,UPI,Card,Credit,Bank,Online}
- `ledger_entries`: shopId required; amount > 0; category required
- `inventory`: shopId required; itemName ≥2; quantity/minQuantity/costPerUnit ≥0; unit ∈ allowed; itemType ∈ allowed
- `inventory_movements`: shopId, inventoryItemId required; movementType ∈ {Purchase,Return,Consumption,Adjustment,Reservation,Release}; quantity ≠ 0; Adjustment requires reason
- `karigars`: shopId required; name ≥2; phone required 10–15; specialization ∈ allowed; status ∈ {Active,Inactive}
- `machines`: shopId required; name, type required; status ∈ {Working,Under Maintenance,Broken}
- `deliveries`: shopId, orderId required; status ∈ {Pending,Delivered,Cancelled}
- `measurements`: shopId, customerId required; shirt/pant dims ∈ [0,150]
- `notifications`: shopId required; message non-empty

## Migration status

- Baseline schema: `20261030150000_stitchcraft_schema.sql` — creates `app_records` + domain tables, RLS enabled, private buckets (public=false).
- Hardening: `20261209120000_reenable_rls_and_app_records_indexes.sql` — re-enables RLS, adds runtime expression indexes, aligns `users.role` check constraint with `tableValidators.js`/`permissions.js` (roles: owner/admin/manager/karigar/tailor/staff), enforces bucket bounds (10 MB, MIME).
- Other migrations: `app_records` (20261030143000), table validations (20261030173000), public invoice token hardening (20261105000000), phase-6 relational scalability (20261106180000), disable app_records RLS (20261123101500).
- A transition script `scripts/migrate_to_relational.js` maps `app_records` documents into normalized typed columns (e.g. orders → `shop_id`, `customer_id`, `karigar_id`, `machine_id`).
- Dual-write: when `isDualWriteEnabled()`, writes also mirror to normalized domain tables.

## Unverified

No ERD diagram, no explicit foreign-key constraints between domain tables (relationships are logical/shop-scoped), and no documented seeding data format beyond `seed.js` (seeds demo shop, karigars, orders — exact payload not inspected).
