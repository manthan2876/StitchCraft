# Backend API Reference

Node.js 22 + Express v5 REST API. Single source of truth for business logic, tenant isolation, authorization, and persistence. Base path: `/api`. Server runs on `http://localhost:5000` locally (port from `PORT` env, default `5000`).

All protected routes require `Authorization: Bearer <Supabase access token>`. Every operational query is scoped to the authenticated user's active `shopId`.

## System & health

| Method | Path | Access | Rate limit | Description |
|---|---|---|---|---|
| `GET` | `/api/status` | Public | 300 / 15m | Basic API status |
| `GET`/`HEAD` | `/api/health` | Public | 300 / 15m | Keep-alive check with lightweight `app_records` ping (`{status:'ok'}` or `503 {status:'degraded'}`) |

## Rate limits (multi-tier)

| Tier | Limit | Window | Applies to |
|---|---|---|---|
| General API | 300 | 15 min | all `/api` |
| Authentication | 10 | 15 min | `/api/auth/login`, `/register`, `/verify` |
| File upload | 30 | 15 min | `/api/upload/*` |
| Destructive | 10 | 15 min | `/api/auth/account/*`, `/update-password`, `/verify-password`, all `DELETE` |
| Public invoice | 60 | 15 min | `GET /api/orders/public/:token` |

Destructive limiter is applied globally to all HTTP `DELETE` methods via `routes/index.js`.

## Auth & Account — `/api/auth`

| Method | Path | Access | Rate limit | Description |
|---|---|---|---|---|
| `POST` | `/register` | Public | 10 / 15m | Register user + provision shop (validates name ≥2, email ≤254, password ≥6, shopName ≥2, phone 10–15 digits) |
| `POST` | `/login` | Public | 10 / 15m | Login via Supabase Auth |
| `POST` | `/verify` | Public | 10 / 15m | Verify email address |
| `POST` | `/forgot-password` | Public | 10 / 15m | Send password-reset recovery email |
| `POST` | `/reset-password` | Protected | 10 / 15m | Set new password using recovery bearer session (≥6 chars) |
| `GET` | `/profile` | Protected | 300 / 15m | Get current user profile + associated shops |
| `PUT` | `/profile` | Protected | 300 / 15m | Update name, phone, avatar |
| `PUT` | `/switch-shop/:id` | Protected | 300 / 15m | Switch active shop context (validates ownership/membership) |
| `PUT` | `/update-password` | Protected | 10 / 15m | Change password |
| `POST` | `/verify-password` | Protected | 10 / 15m | Verify password confirmation |
| `POST` | `/account/download-data` | Owner only | 10 / 15m | Export all shop data as JSON |
| `POST` | `/account/check-conflicts` | Owner only | 10 / 15m | Pre-check entity conflicts before import |
| `POST` | `/account/import-data` | Owner only | 10 / 15m | Import shop data with conflict resolution |
| `POST` | `/account/delete-all-data` | Owner only | 10 / 15m | Wipe all shop records without deleting account |
| `POST` | `/account/delete-account` | Owner only | 10 / 15m | Delete account + cascade shops |

Roles: `owner`, `manager`, `karigar`, `staff` (legacy `admin` maps to owner on mobile). `protect` middleware verifies the token via `supabaseAuthAdmin.auth.getUser(token)`, loads the `User` profile, links legacy profiles missing a Supabase ID, rejects `deleting`/`inactive`/`revoked` statuses, and resolves `shopId` from `X-Shop-Id` header or `user.shopId`.

## Orders — `/api/orders`

| Method | Path | Access | Rate limit | Description |
|---|---|---|---|---|
| `GET` | `/public/:token` | Public | 60 / 15m | Public guest invoice (opaque token; strips internal costs/margins/staff; revocation + 30-day expiry → 410) |
| `GET` | `/` | Protected | 300 / 15m | List orders (filters: `status`, `urgency`, `search`; karigars see only assigned jobs) |
| `POST` | `/` | Protected | 300 / 15m | Create order (idempotency via `Idempotency-Key` header / `idempotencyKey` / `clientMutationId`) |
| `GET` | `/:id` | Protected | 300 / 15m | Order details (payment, measurements snapshot, notes, transactions) |
| `PUT` | `/:id` | Protected | 300 / 15m | Update order (status, karigar, garments, aster deduction) |
| `DELETE` | `/:id` | Protected | 10 / 15m | Delete order + cascade transactions & payments |
| `POST` | `/:id/payments` | Protected | 300 / 15m | Record payment transaction (immutable; recalculates ledger) |
| `POST` | `/:id/notes` | Protected | 300 / 15m | Add timestamped internal workshop note |
| `POST` | `/:id/share-token` | Protected | 300 / 15m | Generate/retrieve guest invoice share token |

Order statuses: `Incoming`, `Measuring`, `Cutting`, `Stitching`, `Checking`, `Ready`, `Delivered`, `Cancelled`.

Aster deduction stages (`ASTAR_DEDUCT_STATUSES`): `Stitching`, `Checking`, `Ready`, `Delivered`. Cancelling restores deducted aster quantity.

Payments are never updated directly — each payment creates an immutable `Transaction`; `syncPaymentFromTransactions()` recalculates totals and status (`Pending`/`Partial`/`Paid`).

## Customers — `/api/customers`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/pending-balances` | Protected | 300 / 15m |
| `GET` | `/` | Protected | 300 / 15m |
| `POST` | `/` | Protected | 300 / 15m |
| `GET` | `/:id` | Protected | 300 / 15m |
| `PUT` | `/:id` | Protected | 300 / 15m |
| `DELETE` | `/:id` | Protected | 10 / 15m |

`GET /pending-balances` aggregates outstanding balances across unpaid/partial orders grouped by customer (Udhar), with WhatsApp reminder links.

## Karigars (artisans) — `/api/karigars`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/` | Protected | 300 / 15m |
| `POST` | `/` | Protected | 300 / 15m |
| `GET` | `/:id` | Protected | 300 / 15m |
| `PUT` | `/:id` | Protected | 300 / 15m |
| `DELETE` | `/:id` | Protected | 10 / 15m |

Specializations: `Stitching`, `Cutting`, `Embroidery`, `Measurements`, `General`. Status: `Active`/`Inactive`.

## Machines — `/api/machines`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/` | Protected | 300 / 15m |
| `POST` | `/` | Protected | 300 / 15m |
| `GET` | `/:id` | Protected | 300 / 15m |
| `PUT` | `/:id` | Protected | 300 / 15m |
| `DELETE` | `/:id` | Protected | 10 / 15m |

Status: `Working`, `Under Maintenance`, `Broken`.

## Inventory — `/api/inventory`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/` | Protected | 300 / 15m |
| `POST` | `/` | Protected | 300 / 15m |
| `GET` | `/:id` | Protected | 300 / 15m |
| `PUT` | `/:id` | Protected | 300 / 15m |
| `DELETE` | `/:id` | Protected | 10 / 15m |

Item types: `Lining`, `Fabric`, `Thread`, `Accessories`, `Other`. Units: `meters`, `pieces`, `rolls`, `yards`, `packs`.

## Ledger (Khata) & expenses — `/api/ledger`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/summary` | Protected | 300 / 15m |
| `GET` | `/journal` | Protected | 300 / 15m |
| `GET` | `/transactions` | Protected | 300 / 15m |
| `GET` | `/expenses` | Protected | 300 / 15m |
| `POST` | `/expenses` | Protected | 300 / 15m |
| `DELETE` | `/expenses/:id` | Owner only | 10 / 15m |

## Deliveries — `/api/deliveries`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/` | Protected | 300 / 15m |
| `PUT` | `/:id/deliver` | Protected | 300 / 15m |

## Notifications — `/api/notifications`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/` | Protected | 300 / 15m |
| `POST` | `/register-device` | Protected | 300 / 15m |
| `PUT` | `/mark-read` | Protected | 300 / 15m |
| `PUT` | `/:id/read` | Protected | 300 / 15m |

Push dispatch: `PUSH_ALLOWED_TYPES` includes `order_due_reminder` and `low_stock`; `payment` and `order_status` are in-app only. Gracefully handles unconfigured Firebase credentials (push count 0, no throw).

## Multi-shop management — `/api/shops`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/` | Protected | 300 / 15m |
| `POST` | `/` | Protected | 300 / 15m |
| `GET` | `/:id` | Protected | 300 / 15m |
| `PUT` | `/:id` | Protected | 300 / 15m |
| `DELETE` | `/:id` | Owner only | 10 / 15m |

Shop fields: `shopName`, phone, address, `upiId` (VPA, must contain `@`, 5–50 chars), `gstin` (exactly 15 chars), `invoicePrefix`, `logoUrl`.

## Staff & roles — `/api/staff`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/` | Owner/Manager | 300 / 15m |
| `POST` | `/` | Owner/Manager | 300 / 15m |
| `PUT` | `/:id/status` | Owner/Manager | 300 / 15m |
| `PUT` | `/:id/role` | Owner only | 300 / 15m |
| `DELETE` | `/:id` | Owner only | 10 / 15m |

Roles: `owner`, `manager`, `staff`, `karigar` (alias `tailor`).

## Dashboard analytics — `/api/dashboard`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `GET` | `/stats` | Protected | 300 / 15m |

Aggregated revenue, active orders by stage, upcoming delivery deadlines, karigar & machine stats.

## Storage uploads — `/api/upload`

| Method | Path | Access | Rate limit |
|---|---|---|---|
| `POST` | `/get-upload-url` | Protected | 30 / 15m |
| `GET` | `/view-url` | Protected | 30 / 15m |
| `GET` | `/view-url/:bucket/:path` | Protected | 30 / 15m |

Signed Supabase storage URLs scoped by shop. Buckets: `profile-images`, `maap-images` (10 MB, MIME-restricted).

## Repairs, sync, reports

`/api/repairs`, `/api/sync`, `/api/reports` are mounted in `routes/index.js`; route handler details are in `controllers/repairController.js`, `controllers/syncController.js`, `controllers/reportController.js` (not exhaustively verified against OpenAPI — no OpenAPI spec exists in the repo).

## Data patterns

- **Order auto-ID**: human-readable `ORD-001` alongside UUID primary keys.
- **Customers**: auto-ID `CUST-XXXXXXXX`.
- **Measurement snapshotting**: order creation snapshots current customer measurements into `order.measurementsSnapshot`; later measurement changes do not alter historic orders.
- **Payment synchronization**: payments never updated directly; immutable `Transaction` records; recalculated totals/status.
- **Aster integration**: auto-deduction on production stages; restore on cancellation.
- **Delegation / outsourcing**: orders can be delegated to another shop (`delegatedToShopId`); partner-tailor view shows agreed outsourced cost, due date one day earlier, stripped customer address/transactions, preserved fabric specs.
- **JSONB document store**: records live in `app_records` (`collection`, `source_id`, `document` JSONB) via `SupabaseModel` adapter with GIN indexes; typed domain tables exist for reporting and a future relational migration (`scripts/migrate_to_relational.js`).

## Validation

Two-tier:
1. Request middleware (`middleware/validationMiddleware.js`) — field-level, returns HTTP 400 with field errors.
2. Table/schema validators (`utils/tableValidators.js` `validateDocument(collection, doc)`) — enforced at write time in `SupabaseModel.persist`; throws `ValidationError` (400).

Phone regex: `^[0-9+]{10,15}$` after stripping spaces/dashes. Email regex bounded to ≤254 chars. Safe `$regex` operator: pattern ≤200 chars, validated flags.

## Tests

57 tests across 18 suites in `stitchcraft-backend/test/`:
`financial_integrity`, `idempotency_and_inventory`, `ledger_and_expenses`, `order_lifecycle`, `pending_balances`, `public_invoice_hardening`, `security_and_scoping`, `shop_isolation`, `staff_management`. Run with `npm test` (Node.js native runner). Syntax check: `find . -name node_modules -prune -o -type f -name '*.js' -print0 | xargs -0 -n1 node --check`.

No OpenAPI/Swagger spec or Postman collection exists in the repository; this reference is derived from route/controller source.
