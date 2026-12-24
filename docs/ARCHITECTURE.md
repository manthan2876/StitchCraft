# Architecture Guide

StitchCraft is a full-stack, multi-tenant tailor shop management platform. This document describes the system boundaries, modules, data flows, validation pipeline, and security architecture as implemented in the source code.

## System overview

Three independently deployable parts share a single Supabase PostgreSQL project:

1. **Backend API** (`stitchcraft-backend/`) — Node.js 22, Express v5, ESM. The single source of truth for business logic, tenant isolation, authorization, and data persistence. Exposes REST over HTTP.
2. **Web Dashboard** (`stitchcraft-frontend/`) — React 19, Vite 8, Tailwind CSS v4, React Router v7. Administrative workspace consumed by shop owners/managers/staff. Calls the backend API and Supabase directly for auth/media.
3. **Mobile App** (`stitchcraft-mobile/`) — Flutter, Dart. Workshop-floor companion for owners/karigars. Calls the backend API (REST via `http` with Supabase bearer auth) and Supabase directly for auth; keeps an offline-first encrypted SQLite cache.

Database: Supabase PostgreSQL. The backend writes through a document adapter (`config/supabaseModel.js`) into a centralized `app_records` table (`collection`, `source_id`, `document` JSONB). Typed domain tables (`users`, `shops`, `customers`, `orders`, `payments`, `transactions`, `ledger_entries`, `inventory`, `karigars`, `machines`, `deliveries`, `notifications`, `action_logs`, plus `inventory_movements`, `sync_mutations`, `shop_memberships`) exist for reporting and a future relational migration. Row Level Security (RLS) is enabled on all tables; the backend connects exclusively with the server-side `service_role` key, which bypasses RLS. Direct client (anon) access has no permissive public policies.

## High-level data flow

```
Mobile / Web client
        | HTTPS (REST + Supabase client)
        v
Backend API (Express)  <---->  Supabase PostgreSQL (service_role, RLS bypassed)
        |                      ^
  authMiddleware (JWT verify)  |  service-role key only (server)
        v                      |
  validationMiddleware         |
  controller + service         |
  SupabaseModel adapter        |
        v                      |
  app_records (JSONB) / domain tables
```

- Every state-changing request carries `Authorization: Bearer <Supabase access token>`.
- `authMiddleware.protect` verifies the token via `supabaseAuthAdmin.auth.getUser(token)`, loads the application `User` profile, enforces active membership status, and resolves the active `shopId` (from `X-Shop-Id` header or the user's `shopId`). Cross-shop access is rejected with 403.
- `validationMiddleware` validates request bodies before handlers run (two-tier validation: middleware + `tableValidators.js` schema rules at write time).
- Writes go through `SupabaseModel.createDocumentModel(collection)`, which validates the document, assigns auto-IDs (`ORD-`, `CUST-` prefixes), upserts into `app_records`, and optionally mirrors to a typed domain table via dual-write when `isDualWriteEnabled()`.
- Reads filter by `shopId` pushed down to PostgREST via JSONB expression indexes (`document->>shopId`), then apply in-memory `matches()` filtering for the full query.

## Modules

### Backend (`stitchcraft-backend/`)

| Module | Responsibility |
|---|---|
| `server.js` | Express app entry: Helmet, CORS, JSON parsers, rate limiters, route mount, graceful SIGTERM/SIGINT shutdown |
| `config/db.js` | Runtime env validation (`validateRuntimeEnv`) + connection config |
| `config/env.js` | `isTestRuntime`, `isServiceRoleKey`, `validateRuntimeEnv` (fail-fast env validation) |
| `config/supabase.js` | Supabase clients: `supabase` (service-role DB/Storage, `accessToken` override prevents user-session header leakage), `supabaseAuthAdmin`, `createAuthClient` (per-request, non-persisting) |
| `config/supabaseModel.js` | `SupabaseModel` document-to-table adapter: query pushdown, hydration, `$or`/`$in`/`$regex` operators, auto-ID, optimistic concurrency (`expectedVersion` → 409), dual-write to domain tables |
| `config/cors.js` | Origin whitelist: default vercel origins + `CLIENT_URL`/`ALLOWED_ORIGINS`; no-origin requests (mobile/curl) allowed; localhost allowed only in non-production |
| `config/permissions.js` | Permission registry (`PERMISSIONS`), role→permission matrix (`ROLE_PERMISSIONS`), owner=`*`, manager, staff, karigar/tailor |
| `controllers/` | Route handlers: `auth`, `customer`, `order`, `shop`, `staff`, `inventory`, `karigar`, `machine`, `ledger`, `delivery`, `dashboard`, `notification`, `upload`, `account`, `repair`, `sync`, `report` |
| `middleware/authMiddleware.js` | `protect`, `authorize(...roles)`, `requirePermission(...)`, `requireAnyPermission(...)` |
| `middleware/validationMiddleware.js` | Field-level validation for customers, orders, payments, inventory, karigars, machines, expenses, register, forgot/reset password |
| `middleware/securityMiddleware.js` | Rate limiters: API (300/15m), auth (10/15m), upload (30/15m), destructive (10/15m), public invoice (60/15m); ID + share-token param validation |
| `middleware/errorMiddleware.js` | Centralized error handler |
| `models/` | Supabase document adapters per collection (User, Shop, Customer, Order, Payment, Transaction, LedgerEntry, Inventory, Karigar, Machine, Delivery, Notification, Measurement, ActionLog) |
| `routes/` | `index.js` central router (mounts sub-routes, applies destructive limiter to all DELETEs, `/api/status`, `/api/health`), plus per-resource route files |
| `services/` | `orderService` (create/update/delete/delegate/revoke/sanitize for partner tailor), `orderLifecycle`, `financialService` (atomic payment/refund), `ledgerService`, `notificationService` (in-app + FCM dispatch), `customerService`, `accountService` (export/import/delete), `serializerService` (role-based field stripping), `queryMetrics`, `dualWriteService` |
| `utils/identifiers.js` | `isValidIdentifier` (UUID / `ORD-` / bounded length) |
| `utils/tableValidators.js` | `validateDocument(collection, doc)` — schema rules per collection; throws `ValidationError` (400) |
| `test/` | 57 tests across 18 suites using Node.js native runner (`node --test`) |
| `seed.js` | Seeds demo shop, karigars, orders |
| `scripts/migrate_to_relational.js` | Migration script to normalized relational tables |

### Frontend (`stitchcraft-frontend/`)

| Module | Responsibility |
|---|---|
| `src/App.jsx` | Route hierarchy + navigation shell |
| `src/main.jsx` | Entry point, Vercel Analytics |
| `src/pages/` | Full-page route components: Dashboard, Orders, OrderDetails, NewOrder (3-step wizard), EditOrder, Customers, CustomerDetails, Karigars, KarigarDetails, Machines, Inventory, Payments, Ledger, Invoices, InvoiceDetails, PublicInvoice, Delivery, StaffManagement, Notifications, Profile, Login, Signup, ForgotPassword, ResetPassword, NotFound |
| `src/features/` | domain hooks + components (dashboard, orders, inventory, ledger, profile) |
| `src/components/common/` | shared atoms (Button, Card, InputField, Modal) |
| `src/components/layout/` | App shell (AppLayout, Sidebar, Topbar) |
| `src/context/` | `AuthContext` (Supabase session + profile), `ThemeContext` (dark/light), `LanguageContext` (i18n EN/HI/GU, 558 keys) |
| `src/hooks/` | `useAuth`, `useCustomers`, `useLedger` |
| `src/services/api.js` | Fetch-based API client with auth interceptor; `src/services/supabase.js` Supabase client + signed URL helper |
| `src/utils/formValidators.js` | ReDoS-safe field validation (email ≤254 chars, phone 10–15 digits, bounds) |
| `src/config/constants.js` | apparel types, order statuses, units |
| `src/config/locales/` | `en.json`, `gu.json`, `hi.json` |
| `test/` | form_validators + formatters (Node native runner) |
| `e2e/` | Playwright e2e suite |

Order statuses (backend + frontend): `Incoming → Measuring → Cutting → Stitching → Checking → Ready → Delivered → Cancelled`.

Aster (lining) deduction statuses: `Stitching`, `Checking`, `Ready`, `Delivered`.

### Mobile (`stitchcraft-mobile/`)

| Module | Responsibility |
|---|---|
| `lib/main.dart` | Entry point: compile-time env config, Supabase + mobile service init |
| `lib/core/config/` | `api_config.dart`, `app_env.dart` (env validation incl. HTTPS-in-release rule), `database_tables.dart`, `sync_registry.dart`, `theme.dart` |
| `lib/core/models/` | `CustomerModel`, `OrderModel`, `MeasurementModel`, `UserModel`, `RepairJobModel`, `LiningItemModel`, `GalleryItemModel` |
| `lib/core/services/` | `auth_service` (Supabase auth + session), `database_service` (orchestrator), `local_db_service` (SQLCipher encrypted SQLite, v5 schema, FK on), `sync_service` (bi-directional REST sync), `sync_worker` (Workmanager callback, 15 min), `whatsapp_service`, `pdf_service`, `notification_service` (local + FCM), `profile_service`, `localization_service`, `theme_service`, `device_contacts_service` |
| `lib/core/services/database/` | SQLite extension mixins: customer, measurement, order, user, others |
| `lib/core/theme/` | `app_theme.dart` (Masterji Dark/Light), `design_tokens.dart` (48 dp min touch target, status hues) |
| `lib/core/widgets/` | NeoCard, PrimaryButton, CustomAppBar, VoiceTextField, SyncIndicator, StateViews, RecordPaymentSheet, WizardProgress, AppSkeleton |
| `lib/core/localization/` | `AppLocalizations` + generated en/gu/hi classes (183 keys per language) |
| `lib/features/auth/` | Login, Signup, RoleSelection, VerifyEmailSheet |
| `lib/features/dashboard/` | MainNavigationContainer, DashboardScreen, MetricCard, DrawerMenu, ActionCard, LineChartPainter |
| `lib/features/orders/` | 5-step create_order wizard (step1 garment, step2 customer, step3 measurements, step4 material, step5 details) + OrderList, OrderDetails, CustomerList, CustomerDetails, InvoiceDetails, Deliveries |
| `lib/features/khata/` | KhataScreen, IncomeList, ExpensesList, UdharList (pending balances + WhatsApp reminder) |
| `lib/features/shop/` | ShopHub, ShopSetup, ShopSettings, Karigars, KarigarDetails, Inventory, InventoryDetails |
| `lib/features/repairs/` | RepairDashboard |
| `lib/features/profile/` | ProfileScreen (profile/shops/settings/security tabs), SyncStatusScreen |
| `lib/features/notifications/` | NotificationsScreen |
| `lib/features/onboarding/` | Splash, LanguageSelection, OnboardingCarousel |
| `test/` | unit_test.dart (theming, phone, env, currency, user role, WhatsApp, theme service), widget_test.dart (NeoCard, SyncIndicator, CreateRepairTicketSheet, dashboard graph isolation, login/signup flows, khata, notifications, language switching) |

## Data flows

### Order creation
1. Client POSTs `/api/orders` with `customerName`, `apparelType`/items, `deliveryDate`, `price`, `aster` fields, idempotency key.
2. `validationMiddleware.validateOrderCreateRequest` + `tableValidators.js` `orders` rules validate.
3. `createOrderService` creates the order with auto-ID `ORD-XXXXXXXX`, snapshots customer measurements into `order.measurementsSnapshot`, creates ledger/payment records.
4. If `needsAster` and status enters an `ASTAR_DEDUCT_STATUSES` stage, aster quantity is deducted from active inventory; cancelling restores it.
5. Role-based serialization (`serializeOrderForRole`) strips internal costs/margins/staff assignments for non-owner views; partner-tailor view shows agreed outsourced cost, due date one day earlier, stripped customer address/transactions.

### Payment recording
1. POST `/api/orders/:id/payments`. Payments are never updated directly.
2. Each payment creates an immutable `Transaction`; `syncPaymentFromTransactions()` recalculates `totalPaid`, `balanceAmount`, and status (`Pending`/`Partial`/`Paid`).

### Udhar (pending balances)
`GET /api/customers/pending-balances` aggregates outstanding balances across unpaid/partial orders grouped by customer; formats WhatsApp reminder links.

### Offline / sync (mobile)
1. Writes go to local encrypted SQLite first; a `sync_mutations` queue tracks pending creates/updates/deletes.
2. `SyncService` pushes pending creates, sends authenticated DELETE for local deletions, pulls remote changes without auto-deleting local records, and surfaces malformed responses.
3. `SyncWorker` registers one authenticated, connected periodic task every 15 minutes; failed tasks return failure for platform retry.
4. `SyncStatusScreen` shows offline queues, last sync timestamps, failed mutation details, and a manual "Sync Now" trigger.

## Security architecture

- **Tenant isolation**: every operational collection filtered on `shopId` (`req.user.shopId`); `protect` middleware enforces; `X-Shop-Id` header validated against ownership/membership.
- **Role-based access**: `owner` (`*`), `manager`, `staff`, `karigar`/`tailor` permission matrix in `config/permissions.js`; enforced via `authorize`, `requirePermission`, `requireAnyPermission`. Owner-only: deletions, shop export/delete, staff role assignment/removal.
- **Two-tier validation**: request middleware + `tableValidators.js` schema rules at the model layer.
- **ReDoS protection**: bounded, deterministic non-backtracking regexes; input length bounds before matching (email ≤254).
- **Rate limiting**: multi-tier (API/auth/upload/destructive/public invoice) via `express-rate-limit`; destructive limiter applied to all DELETE routes.
- **Secrets**: `SUPABASE_SERVICE_ROLE_KEY` server-only, validated to be a service-role key (`sb_secret_` prefix or JWT `role === service_role`); anon keys cannot write `app_records`. Per-request `createAuthClient` never persists sessions; `accessToken` override on the server client prevents user sessions overriding the service-role header.
- **CORS**: strict origin whitelist; 403 on disallowed origins; no-origin (mobile/curl) permitted; localhost only in non-production.
- **Public invoices**: `GET /api/orders/public/:token` uses opaque `shareToken`/`shareTokenHash`, enforces revocation + 30-day expiry (HTTP 410), strips wholesale costs, profit margins, karigar assignments, internal notes; 60/15m rate limit.
- **Storage**: private buckets `profile-images`, `maap-images` (10 MB, MIME-restricted); signed URLs via `/api/upload`.
- **Graceful shutdown**: SIGTERM/SIGINT with 10s force-exit fallback.
- **Firebase Admin** (optional): FCM push dispatch; gracefully handles unconfigured credentials.

## Trust boundaries

- Backend trusts only the Supabase service-role key for DB writes; end-user tokens are verified but never used as the DB authorization header.
- Mobile/backend boundary: backend URLs must be HTTPS in release builds (enforced by `AppEnv.validate`); HTTP allowed only for local development.
- Client-side (web/mobile) never sees `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_JWT_SECRET`, or `POSTGRES_*` vars.
