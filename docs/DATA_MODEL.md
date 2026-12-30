# Data model

The maintained schema is `stitchcraft_v3`, created by [`20261231010000_stitchcraft_v3_schema.sql`](../supabase/migrations/20261231010000_stitchcraft_v3_schema.sql).

## Tables

| Table | Purpose |
|---|---|
| `shops` | One shop per owner, shop settings, sequence, purge state |
| `households` | Customer family groups |
| `customers` | Customers belonging to an optional household |
| `garment_types` | Rate card and JSON measurement templates |
| `measurements` | Customer measurements; JSON data can be merged by key |
| `orders` | Customer order metadata and public share state |
| `garments` | Garment items, status, due date, price, lining, and photo paths |
| `payments` | Append-only payments and refunds |
| `sync_mutations` | Idempotent committed sync responses |

## Derived values

Stored monetary values use integer paise. Order totals are derived from garment prices and lining costs. `order_balances` derives total, paid, and outstanding amounts.

## RPCs

- `create_order`
- `add_payment`
- `cancel_order`
- `delete_order`
- `apply_sync_mutation`

The sync RPC applies a change and records its mutation response in one transaction.

## Removed legacy concepts

The v3 migration removes the legacy profile, staff, inventory, expense, notification, repair, share-links, garment-photo, and multi-shop concepts. The web and mobile clients are being reduced to v3 families, customers, catalog, garments, orders, payments, profile, dashboard, and public invoices.

## Local mobile mirror

The mobile SQLite mirror contains v3 entities plus `shop_settings`, `sync_mutations`, and `mutation_outbox`. Local entity metadata uses `version`, `seq`, `sync_status`, and soft-delete fields where applicable.
