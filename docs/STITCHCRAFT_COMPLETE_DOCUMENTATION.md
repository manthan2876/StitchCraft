# StitchCraft — Complete Technical & Functional Documentation

> **Last updated:** 2026-12-30  
> **Branch:** `feat/offline-first-mobile-order-flow` (commit `28597a3`)  
> **Source of truth:** Directly audited from `services/api`, `apps/web`, `apps/mobile`, `supabase/migrations/`, and `supabase/config.toml`. Where legacy docs (`README.md`, `docs/DATA_MODEL.md`) or unmigrated endpoints differ from the live `/v1` implementation, those discrepancies are explicitly flagged in [Section 11](#11-known-drift-legacy-endpoints--technical-debt).

---

## Table of Contents

1. [Overview & Monorepo Architecture](#1-overview--monorepo-architecture)
2. [All Features & Functionality](#2-all-features--functionality)
3. [End-to-End System & Business Flows](#3-end-to-end-system--business-flows)
4. [UI Flows (Web & Mobile)](#4-ui-flows-web--mobile)
5. [Database Structure (Supabase PostgreSQL & Mobile SQLCipher)](#5-database-structure-supabase-postgresql--mobile-sqlcipher)
6. [Backend API Implementation (`services/api`)](#6-backend-api-implementation-servicesapi)
7. [API Integration — Web App (`apps/web`)](#7-api-integration--web-app-appsweb)
8. [API Integration — Mobile App (`apps/mobile`)](#8-api-integration--mobile-app-appsmobile)
9. [Dependencies Reference](#9-dependencies-reference)
10. [Configuration, Localization, Security & Testing](#10-configuration-localization-security--testing)
11. [Known Drift, Legacy Endpoints & Technical Debt](#11-known-drift-legacy-endpoints--technical-debt)

---

## 1. Overview & Monorepo Architecture

**StitchCraft** is a multi-tenant tailoring & boutique management platform designed for Indian tailors (supporting **Gujarati**, **English**, and **Hindi**). It provides customer CRM, garment catalog management, measurements & Maap (sample garment) photo capture, multi-garment order booking, alteration scheduling, payment/Khata (udhar) tracking, WhatsApp status updates, shareable UPI-enabled public invoices, and offline-first mobile sync.

### High-Level Architecture

```mermaid
flowchart TB
    subgraph Clients["Client Applications"]
        Web["apps/web\nReact 19 + Vite 8 + Tailwind v4\n(SPA on Vercel)"]
        Mobile["apps/mobile\nFlutter + SQLCipher Offline DB\n(Android / Linux)"]
        Guest["Customer Browser\nPublic Invoice Viewer\n(/invoice/share/:token)"]
    end

    subgraph AuthStorage["Supabase Cloud"]
        SupaAuth["Supabase Auth\n(JWT, Email OTP, Password Reset)"]
        SupaDB[("PostgreSQL\nSchema: stitchcraft_v2\n+ RLS + Atomic RPCs")]
        SupaStorage["Supabase Storage (Private)\nprofile-images / maap-images"]
    end

    subgraph Backend["services/api (@stitchcraft/api)"]
        Express["Express 5.2 API Server\n/v1/* REST Endpoints\nHelmet + CORS + Rate Limit"]
    end

    subgraph External["External Services"]
        WhatsApp["WhatsApp (wa.me deep links)"]
        FCM["Firebase Cloud Messaging\n(Mobile Push)"]
        UPI["UPI Deep Links & QR\n(api.qrserver.com / upi://pay)"]
    end

    Web -->|"Email/Password, Refresh JWT"| SupaAuth
    Mobile -->|"Email/Password, OTP, Refresh JWT"| SupaAuth
    Web -->|"Bearer JWT + JSON"| Express
    Mobile -->|"Bearer JWT + Idempotency-Key"| Express
    Guest -->|"No Auth (30 req/min limit)"| Express
    Web -->|"Signed PUT Upload"| SupaStorage
    Mobile -->|"Signed PUT Upload"| SupaStorage
    Express -->|"Auth Admin & Per-User RLS Client"| SupaDB
    Express -->|"Verify Token"| SupaAuth
    Express -->|"Signed Upload/View URLs (900s)"| SupaStorage
    Web -.-> WhatsApp
    Mobile -.-> WhatsApp
    Guest -.-> UPI
    Mobile -.-> FCM
```

### Monorepo Layout

| Path | Package / Name | Role |
|---|---|---|
| `services/api` | `@stitchcraft/api` v`1.1.0` | Node `>=22` / Express `5.2.1` REST API mounted at `/v1` |
| `apps/web` | `frontend` v`1.1.0` | React `19.3.1` + Vite `8.4.5` + Tailwind CSS `4.3.3` SPA |
| `apps/mobile` | `stitchcraft` v`1.1.0+2` | Flutter (Dart `^3.10.7`) offline-first mobile app (SQLCipher + Workmanager) |
| `supabase/` | `stitchcraft` | Local Supabase config (`config.toml`), migrations, RLS/permission tests |
| `contracts/` | — | Shared API contracts directory |
| `docs/` | — | Technical documentation |

---

## 2. All Features & Functionality

### 2.1 Authentication & Account Lifecycle
- **Sign up & Email Verification:** Creates a Supabase Auth user, supports OTP verification (mobile `VerifyEmailSheet`) or email link verification with resend (web `Signup.jsx`).
- **Bootstrap Shop (`/v1/me/bootstrap`):** First-time login without a `shopId` routes to onboarding (`Onboarding.jsx` / `shop_setup_screen.dart`), creating `profiles` and `shops` rows with default `daily_capacity: 3`.
- **Login & Token Refresh:** Supabase Auth manages JWT sessions. Both web and mobile attach `Authorization: Bearer <access_token>` and refresh expired tokens automatically.
- **Password Recovery & Change:** Email reset links (`resetPasswordForEmail`) and in-app password updates (`updateUser`).
- **Data Export & Account Deletion:** JSON backup export via `GET /v1/account/export` and permanent deletion via `DELETE /v1/account` (requires `{ confirm: 'DELETE' }`).

### 2.2 Multi-Tenant Shop Management
- Every shop is scoped by `shops.owner_id` = Supabase Auth user ID.
- Backend `protect` middleware resolves `req.shopId` strictly from the authenticated user's DB record and **ignores** any client-supplied `X-Shop-Id` header.
- Shop settings include `name`, `phone`, `address`, `upiId`, `dailyCapacity`, and preferred `language` (`gu`, `en`, `hi`).

### 2.3 Garment Catalog
- Full CRUD for shop-specific garment types (`garment_catalog`).
- Stores default stitching price (`default_price_paise`), dynamic `measurement_fields` chips (suggested + custom fields), and optional `sample_image_path` stored privately in `maap-images` with 900-second signed view URLs.
- Optimistic concurrency via integer `version` on update/delete.
- Available on both web (`/catalog`) and mobile (`GarmentCatalogScreen`, offline-first via `garment_catalog` table + outbox sync, opened from Shop Settings).

### 2.4 Households (Families), Customers (CRM) & Measurements / Maap
- **Family-First Households (`households`):** Groups customers into families with shared `family_name`, `phone`, `address`, `area`, member count, and rolled-up family balance (`household_balances` view). Full CRUD via `/v1/households` (web `/families`, `/families/:id`; mobile `HouseholdRepository` & `FamilyDetailsScreen`).
- **Customer CRUD:** Name (min 2 chars), optional `phone` (nullable under household model), optional `household_id`, email, address, notes, soft delete (`deleted_at`), optimistic locking (`version`), cursor-based pagination (`seq <= cursor`).
- **Device Contact Import (Mobile):** `flutter_contacts` via `device_contacts_service.dart`.
- **Dual Measurement Modes:**
  1. **Structured Measurements:** Dynamic merged fields from the garment catalog, saved as a unified `'profile'` measurement record per customer (plus a `measurementsSnapshot` embedded on order creation).
  2. **Maap (Sample Garment) Photo:** Required photo upload (compressed on mobile, ≤5MB on web / ≤10MB on API) to private bucket `maap-images`, linked to a garment via `garment_photos`.

### 2.5 Orders, Garments & Alterations
- **Unified Order Creation:** Atomic PostgreSQL RPC `create_order_atomic` creates the order (with race-free sequential `order_number`, e.g. `ORD-0001`, and `tag_no`), optional new household/customer, all garment line items (with optional lining/Astar toggle & charge), optional advance payment, and measurements snapshot inside a single transaction with `Idempotency-Key` deduplication.
- **Per-Garment Lifecycle:** Each garment has its own `tag_no`, `due_date`, `price_paise`, `lining_paise`, `urgent`, `has_sample`, `sample_returned_at`, `delivered_at`, `alteration_count`, and status: `pending` → `stitching` → `ready` → `delivered` (or `cancelled`).
- **Alteration Scheduling:** `POST /v1/garments/:id/alteration` increments `alteration_count`, updates `due_date`, and resets status to `pending`.
- **Cancellation & Soft Delete:** `POST /v1/orders/:id/cancel` marks `cancelled_at` and cancels open garments. `DELETE /v1/orders/:id` soft-deletes the order and its garments.

### 2.6 Payments, Balances & Khata (Udhar)
- **Atomic Payments:** `POST /v1/orders/:id/payments` calls `record_payment_atomic` for `advance`, `payment`, or `refund`. Enforces positive integer paise amounts and prevents overpayment (`OVERPAYMENT`) or over-refund (`REFUND_EXCEEDS_PAID`).
- **Order Balances View:** `GET /v1/balances` reads the RLS-enforced PostgreSQL view `order_balances`, supporting `onlyPending=true` and pagination.
- **Currency Convention:** All backend monetary values use integer **paise** (`1 INR = 100 paise`). Clients convert via `paiseToRupees` / `rupeesToPaise` (`v1Adapters.js`) and `CurrencyUtils` (mobile).

### 2.7 Public Invoice Sharing & UPI Payments
- Authenticated owner generates a 32-byte `base64url` token via `POST /v1/orders/:id/share-link`. Only its **SHA-256 `token_hash`** is persisted, with configurable expiry (`SHARE_LINK_TTL_DAYS`, default `7`).
- Revocation via `DELETE /v1/orders/:id/share-link` sets `revoked_at = now`.
- Public endpoint `GET /v1/public/invoices/:token` returns a privacy-safe invoice (customer name only, no customer phone/address) with `Cache-Control: no-store`, `Referrer-Policy: no-referrer`, `X-Robots-Tag: noindex, nofollow`, and a 30 req/min rate limit.
- Web `PublicInvoice.jsx` displays shop branding, line items, balance status, printable layout (`window.print()`), a UPI QR code (`api.qrserver.com`), and a `upi://pay` deep link when `balancePaise > 0`.

### 2.8 Dashboard, Calendar & Reminders
- **Today / Reminders (`GET /v1/today`):** Splits open garments (`pending|stitching|ready`) into `late`, `today`, and `tomorrow` using **IST (`Asia/Kolkata`)**.
- **Calendar Load (`GET /v1/calendar/load`):** Date-range garment query (`from`, `to`) for workload visualization.
- **Dashboard Metrics & Charts:**
  - Web: 4 KPI cards, `RecentOrders` table with inline status updates, SVG dual-series `WeeklyStitchingChart` (completed order value vs. net income over rolling 7 days), `DashboardCalendar`, and `RemindersPanel`.
  - Mobile: Metric cards, `fl_chart` / `line_chart_painter.dart`, quick actions, and live sync pill.

### 2.9 WhatsApp Integration & Notifications
- **WhatsApp (`wa.me`):** Both web (`whatsapp.js`) and mobile (`WhatsAppService`) format localized (`en`/`gu`/`hi`) messages for order status updates, balance/Udhar reminders, greetings, and invoice links.
- **Local Reminders (Mobile):** `flutter_local_notifications` + `timezone` (`Asia/Kolkata`) for scheduled due-date alerts.
- **Push Notifications (Mobile):** `firebase_messaging` initializes FCM and posts device tokens to `/notifications/register-device` *(see Section 11 for backend route status)*.

### 2.10 Offline-First Sync Engine (Mobile)
- AES-encrypted local SQLite database (`sqflite_sqlcipher`, `stitchcraft_v2.db`, paise-only clean v2 schema) with per-device 256-bit key in `FlutterSecureStorage`.
- Local-first atomic writes enqueue records into `mutation_outbox` with client-generated UUIDs.
- `SyncService` pushes up to 50 pending mutations per batch to `POST /v1/sync/push` in strict foreign-key dependency order (`SyncRegistry`): `households` → `customers` → `measurements` / `garment_catalog` → `orders` → `garments` → `garment_photos` / `payments`.
- Debounced auto-sync (`SyncService.scheduleAutoSync`, 1.5s delay) triggers on local data signals (`orderSignal`, `customerSignal`), alongside app start, foreground resume, and background `Workmanager` (every 15 min on network).
- Server-side idempotency (`sync_mutations`) returns `duplicate` only when `response.applied === true`, allowing retry of previously failed/null mutations and handling duplicate primary-key inserts as `applied`.
- `SyncService.resyncAllLocalData()` clears failed outbox rows and re-queues all local non-deleted records (and payments whose parent order is active) in dependency order while preserving UUIDs.
- `SyncStatusScreen` displays three plain-word states (`Saved online`, `Waiting for internet`, `Needs your attention`), shows `last_error` reasons for failed items, and provides manual sync & full resync actions.
- Pull sync (`GET /v1/sync/changes?since=<seq>&limit=500`) merges incremental changes without overwriting records that have active `pending` or `conflict` outbox rows.

### 2.11 Extra Mobile Utilities
- **PDF Invoice Generation & Printing:** `pdf` + `printing` + `share_plus`.
- **Voice Input:** `speech_to_text` (`VoiceTextField`).
- **QR / Barcode Scanning:** `mobile_scanner`.
- **Image Compression:** `flutter_image_compress`.

### 2.12 Localization (i18n / l10n) & Theming
- **Languages:** Gujarati (`gu`, **default** on both web and mobile), English (`en`), Hindi (`hi`).
- **Web Themes:** Light, Dark, System (`prefers-color-scheme`), toggled via `light-theme` / `dark` classes and `data-theme`.
- **Mobile Themes:** Material 3 flat bordered "paper & ticket" design (`#F6F2EA` light, `#1C1A17` dark/"Masterji"), bundled offline fonts (`Inter`, `NotoSansGujarati`, `NotoSansDevanagari`).

---

## 3. End-to-End System & Business Flows

### 3.1 Authentication & Shop Bootstrap Flow

```mermaid
sequenceDiagram
    actor User
    participant Client as Web / Mobile App
    participant SupaAuth as Supabase Auth
    participant API as Express /v1 API
    participant DB as stitchcraft_v2 DB

    User->>Client: Sign Up / Log In
    Client->>SupaAuth: signUp() or signInWithPassword()
    SupaAuth-->>Client: Session (access_token + user.id)
    Client->>API: GET /v1/me (Bearer token)
    API->>SupaAuth: auth.getUser(token)
    SupaAuth-->>API: supabaseUser
    API->>DB: Query profiles & shops by owner_id
    alt First-time user (no shop)
        API-->>Client: { profile: null, shop: null }
        Client->>User: Show Onboarding / Shop Setup
        User->>Client: Submit shop details
        Client->>API: POST /v1/me/bootstrap
        API->>DB: Upsert profiles + Create shops row
        API-->>Client: { profile, shop }
    else Existing user
        API-->>Client: { profile, shop }
    end
    Client->>User: Navigate to Dashboard / Home
```

### 3.2 Unified Order Creation Flow (with Photo & Idempotency)

```mermaid
sequenceDiagram
    actor Tailor
    participant Client as Web / Mobile
    participant API as /v1 API
    participant Storage as Supabase Storage (maap-images)
    participant RPC as PostgreSQL create_order_atomic

    Tailor->>Client: Select/create customer, add garments, lining, due date, advance
    opt Maap or sample photo attached
        Client->>API: POST /v1/uploads { bucketName: 'maap-images', fileName, mimeType, fileSize }
        API-->>Client: { signedUrl, path }
        Client->>Storage: HTTP PUT raw file bytes to signedUrl
        Storage-->>Client: 200 OK
    end
    Client->>API: POST /v1/orders + Idempotency-Key
    API->>RPC: create_order_atomic(p_shop_id, p_garments, p_advance_paise, ...)
    RPC-->>API: { order, garments, payment, balancePaise }
    API-->>Client: 201 Created
    opt Measurement mode
        Client->>API: PATCH /v1/measurements/:id or POST /v1/customers/:id/measurements
    end
    opt Photo uploaded
        Client->>API: POST /v1/garments/:id/photos { path, kind: 'sample'|'cloth'|'design' }
        API->>Storage: Verify object exists, size 1B-10MB, MIME valid
        API-->>Client: 201 Created { photo }
    end
    Client->>Tailor: Open Order Details
```

### 3.3 Public Invoice Sharing & Payment Flow

```mermaid
sequenceDiagram
    actor Tailor
    actor Customer
    participant Client as Web / Mobile
    participant API as /v1 API
    participant DB as stitchcraft_v2 DB
    participant WebInv as PublicInvoice.jsx

    Tailor->>Client: Click Share Invoice / Send WhatsApp
    Client->>API: POST /v1/orders/:id/share-link
    API->>DB: Store SHA-256(token) + expires_at in share_links
    API-->>Client: 201 { shareLink, token, url }
    Client->>Customer: Open wa.me with localized message + /invoice/share/:token
    Customer->>WebInv: Opens link in browser
    WebInv->>API: GET /v1/public/invoices/:token (no auth, 30 req/min)
    API->>DB: Lookup token_hash (410 if missing/revoked/expired)
    API-->>WebInv: Privacy-safe invoice + shop UPI ID + balancePaise
    WebInv->>Customer: Render printable invoice + UPI QR / upi://pay link
```

### 3.4 Mobile Offline-First Sync Flow

```mermaid
flowchart LR
    Action["User Action\n(Create/Edit/Delete)"] --> LocalDB["Write to stitchcraft_v2.db\n+ enqueue mutation_outbox"]
    Trigger["Trigger:\nApp Start / Resume / Auto-sync (1.5s) /\nWorkmanager 15m / Manual"] --> Push["POST /v1/sync/push (max 50)\nDependency Order:\nhouseholds → customers →\nmeasurements / garment_catalog →\norders → garments →\ngarment_photos / payments"]
    Push --> Result{"Server Result"}
    Result -->|"applied / duplicate"| Done["Delete from mutation_outbox"]
    Result -->|"conflict"| Conflict["Mark status='conflict'\nStore serverRow JSON"]
    Result -->|"rejected"| Failed["Mark status='failed'\nStore last_error (retryable)"]
    Done --> Pull["GET /v1/sync/changes?since=seq\n(skip pending/conflict rows)"]
    Pull --> Signal["Broadcast DB Signals\n(orderSignal, customerSignal)"]
```

---

## 4. UI Flows (Web & Mobile)

### 4.1 Web App Routes & Flows (`apps/web/src/App.jsx`)

- **Public Routes:**
  - `/login` → Email/password sign-in, show/hide toggle, language & theme switchers.
  - `/signup` → Shop + user signup, email verification notice with resend button.
  - `/forgot-password` → Send password reset email.
  - `/reset-password` → Validate recovery session token and update password.
  - `/onboarding` → First-time shop setup (`POST /v1/me/bootstrap`).
  - `/invoice/:id` and `/invoice/share/:id` → Unauthenticated printable invoice & UPI QR (`PublicInvoice.jsx`).
- **Authenticated Shell (`AppLayout` + `RoleGuard`):**
  - `/` → Redirects to `/dashboard`.
  - `/dashboard` → KPI cards (link to filtered `/orders` or `/customers`), `RecentOrders`, `WeeklyStitchingChart`, `DashboardCalendar`, `RemindersPanel`.
  - `/families` → Family (household) directory with search, member counts, balances, and Add Family modal.
  - `/families/:id` → Family details with edit/delete, household balance summary, family members CRUD, and family order history.
  - `/orders` → Tabs (`All`, `Pending`, `Stitching`, `Ready`, `Delivered`, `Cancelled`), URL query filters (`?due=today|late`, `?created=today`, `?status=`), search, inline status dropdown, delete modal.
  - `/new-order` → Existing/new customer selector, catalog garment items with quantity/price/lining/fabric notes, delivery date, advance, Maap photo OR Measurements mode.
  - `/orders/:id` → Garment breakdown, Maap image/measurements, `PaymentModal`, payment history, WhatsApp update (auto-creates/caches share link), share/revoke invoice, `AlterationModal`, cancel/delete order, internal notes.
  - `/orders/:id/edit` → Edit delivery date, shared status, per-garment price/lining/fabric notes, or delete order.
  - `/payments` → Summary cards, sticky audit ribbon, search + status tabs (`All`, `Pending`, `Paid`, `Partial`), Collect Payment modal.
  - `/customers` → Card grid, search, order counts, Add Customer modal (also triggered by FAB `?action=new`).
  - `/customers/:id` → Overview & Measurements tabs (unified anatomical card merging default, catalog, and saved fields), WhatsApp greeting, Book New Order shortcut, edit/delete modals.
  - `/catalog` → Garment catalog CRUD grid with default price, measurement field chips, sample image upload.
  - `/profile` → Avatar upload (`profile-images`, `<1MB`) + 4 tabs: `ProfileTab`, `ShopInfoTab`, `SettingsTab` (theme, language, date format, Export JSON, Delete Account), `ChangePasswordTab`.
  - `*` → `NotFound` (404).
- **Global Navigation:** Responsive `Sidebar` (260px), `Topbar` (mobile menu, page title, search dropdown, language & theme switchers, avatar), and global FAB (`/new-order`, `/customers?action=new`, `/customers`).

### 4.2 Mobile App Routes & Flows (`apps/mobile/lib/main.dart`)

- **Startup & Onboarding:**
  - `/` (`SplashScreen`, 2s delay) → routes to `/home` (logged in + token + `shopId`), `/shop_setup` (logged in without `shopId`), `/onboarding` (language selected), or `/language`.
  - `/language` → `/onboarding` (`OnboardingCarouselScreen`) → `/login` or `/signup` (`VerifyEmailSheet` OTP) → `/shop_setup` → `/home`.
  - Also registered: `/role_selection`.
- **Main Shell (`/home` — `MainNavigationContainer`):**
  - 4-tab `IndexedStack` + center `+` button:
    1. **Home** (`DashboardScreen`)
    2. **Orders** (`OrderListScreen`)
    3. **[+]** → `/create_order` (`NewOrderScreen`, unified single-screen creation)
    4. **Payments** (`KhataScreen` — tab 0, `/payments` opens tab 1)
    5. **More** (`MoreHubScreen`)
  - Android back button returns from non-zero tabs to Home before exiting.
- **Secondary Screens:**
  - `/orders_pending`, `/order_details`, `/deliveries`
  - `/customers`, `/customer_details` (with `add_measurements_bottom_sheet`), `FamilyDetailsScreen` (pushed from customer/family flows)
  - `/invoices`, `/invoice_details` (PDF generation, printing, sharing)
  - `/profile` (tabs: profile, security, settings, shops, shop manage), `/shop_settings` (links to offline-first `GarmentCatalogScreen`)
  - `/sync_status` (three plain-word states, `last_error` display for failed items, manual sync & `resyncAllLocalData` trigger)

---

## 5. Database Structure (Supabase PostgreSQL & Mobile SQLCipher)

### 5.1 Supabase PostgreSQL (`stitchcraft_v2`)

> **Local Supabase dev ports** (`supabase/config.toml`, `project_id = "stitchcraft"`): API `54321`, DB `54322`, Studio `54323`. Key `stitchcraft_v2` migrations in `supabase/migrations/`: `20261223000000_stitchcraft_v2_garment_schema.sql`, `20261225020000_stitchcraft_v2_relationships.sql`, `20261225030000_garment_catalog.sql`, `20261225040000_atomic_order_and_payment_rpcs.sql`, `20261228000000_customers_address.sql`, `20261228010000_unique_tag_no.sql`, `20261228020000_garments_notes.sql`, `20261228030000_order_tags_and_measurements_snapshot.sql`, and `20261229000000_households_and_order_number.sql`.

#### Core Tables

| Table | Purpose | Key Columns Referenced by API |
|---|---|---|
| `profiles` | User profile linked to Supabase Auth | `id` (Auth UID), `display_name`, `language` (`gu`/`en`/`hi`), `avatar` |
| `shops` | Multi-tenant shop record | `id`, `owner_id`, `name`, `phone`, `address`, `upi_id`, `daily_capacity`, `language` |
| `households` | Family groups for customers | `id`, `shop_id`, `seq`, `family_name`, `phone`, `address`, `area`, `version`, `deleted_at` |
| `customers` | Shop CRM clients (family members) | `id`, `shop_id`, `household_id` (FK → `households`), `seq`, `name`, `phone` (nullable), `email`, `address`, `notes`, `version`, `deleted_at` |
| `garment_catalog` | Shop garment templates & default pricing | `id`, `shop_id`, `seq`, `name`, `default_price_paise`, `measurement_fields`, `sample_image_path`, `version`, `deleted_at` |
| `orders` | Customer orders | `id`, `shop_id`, `seq`, `customer_id`, `order_number` (`ORD-0001`), `tag_no`, `ordered_on`, `total_paise`, `notes`, `measurements_snapshot`, `cancelled_at`, `version`, `deleted_at` |
| `garments` | Individual garment line items inside an order | `id`, `shop_id`, `order_id`, `seq`, `tag_no`, `garment_type`, `due_date`, `status` (`pending\|stitching\|ready\|delivered\|cancelled`), `price_paise`, `lining_paise`, `urgent`, `has_sample`, `sample_returned_at`, `delivered_at`, `alteration_count`, `notes`, `version`, `deleted_at` |
| `measurements` | Customer measurement records | `id`, `shop_id`, `seq`, `customer_id`, `garment_type`, `values` (JSON object), `taken_on`, `version`, `deleted_at` |
| `payments` | Advances, payments, and refunds | `id`, `shop_id`, `seq`, `order_id` (composite FK `shop_id, order_id` → `orders`), `kind` (`advance\|payment\|refund`), `amount_paise`, `method`, `paid_at` |
| `garment_photos` | Metadata linking garments to private storage | `id`, `shop_id`, `seq`, `garment_id`, `path` / `storage_path`, `kind` (`cloth\|sample\|design`) |
| `share_links` | Expiring/revocable public invoice links | `id`, `shop_id`, `order_id`, `token_hash` (SHA-256), `expires_at`, `revoked_at` |
| `sync_mutations` | Idempotency ledger for `/v1/sync/push` | `shop_id`, `mutation_id`, `request_hash`, `response` |

#### Views & Atomic RPC Functions
- **View:** `order_balances` — RLS-enforced computed balance summary per order (`balance_paise`, ordered descending in `GET /v1/balances`).
- **View:** `household_balances` — RLS-enforced (`security_invoker = true`) family balance rollup summing non-deleted, non-cancelled orders across each household's members.
- **RPC:** `next_order_number(p_shop_id)` — generates the next sequential per-shop `ORD-XXXX` code.
- **RPC:** `create_order_atomic` — parameters: `p_shop_id`, `p_order_id`, `p_customer_id`, `p_new_customer` (also creates/links a household if `householdId` is omitted), `p_ordered_on`, `p_notes`, `p_garments`, `p_advance_paise`, `p_advance_method`, `p_idempotency_key`, `p_measurements_snapshot`, `p_order_number`.
- **RPC:** `record_payment_atomic` — records `advance`, `payment`, or `refund` atomically; raises `ORDER_NOT_FOUND`, `REFUND_EXCEEDS_PAID`, or `OVERPAYMENT`.

#### Storage Buckets (Private, Signed URLs, 10MB max)
- `profile-images` — User avatars (path prefix `${shopId}/...`).
- `maap-images` — Maap sample garment photos, cloth/design photos, and catalog sample images (path prefix `${shopId}/...`).
- Allowed MIME types: `image/jpeg`, `image/jpg`, `image/png`, `image/webp`, `image/heic`, `application/pdf`.
- Signed view URL TTL: `900` seconds (15 minutes).

#### Multi-Tenancy & Concurrency Patterns
- **RLS Isolation:** `createPerUserClient(accessToken)` passes the caller's JWT to Supabase PostgreSQL so RLS enforces tenant isolation at the database layer.
- **Optimistic Locking:** Mutable entities require integer `version` on `PATCH` (and optionally `DELETE`), returning `409 Conflict` when stale.
- **Cursor Pagination:** Uses monotonically increasing `seq` (`seq <= cursor` descending for lists, `seq > since` ascending for `/v1/sync/changes`).
- **Soft Deletes:** `deleted_at` timestamp used on `customers`, `garment_catalog`, `orders`, `garments`, and `measurements`. (`garment_photos` is hard-deleted alongside storage object removal.)

### 5.2 Mobile Local Database (SQLCipher — `stitchcraft_v2.db`)
- Engine: `sqflite_sqlcipher` with AES encryption; 256-bit random key stored in `FlutterSecureStorage` (`stitchcraft_sqlcipher_key_v1`). Fresh installs open `stitchcraft_v2.db` at `version: 1` (clean paise-only v2 schema); `upgradeTableStatements` also defines migration `11` to drop legacy tables (`repair_jobs`, `inventory_movements`, `inventory`, `expenses`, `lining_items`, `gallery_items`). Web platform falls back to an in-memory map.
- Tables synced via `SyncRegistry` (strict push order):
  1. `shop` (read-only)
  2. `households`
  3. `customers`
  4. `measurements`, `garment_catalog`
  5. `orders`
  6. `garments`
  7. `garment_photos`, `payments` (immutable `create`-only event)
- Additional local tables: `users`, `shop_settings`, and `mutation_outbox` (includes `conflict_server_json`, `last_error`, `retry_count`, and unique `client_mutation_id`).
- Cross-shop safety: Local SQLite data is wiped on logout or when switching to a different `shopId`.

---

## 6. Backend API Implementation (`services/api`)

### 6.1 Entry Point & Middleware Pipeline (`src/server.js`)
1. `trust proxy = 1` (for Render `X-Forwarded-For`).
2. `helmet({ crossOriginResourcePolicy: { policy: 'cross-origin' } })`.
3. `corsMiddleware` (`config/cors.js`): allows configured Vercel origins (`stitchcraft-swart.vercel.app`, `stitchcraft-frontend.vercel.app`, `stitchcraft-manthan152876.vercel.app`) + `CLIENT_URL` + `ALLOWED_ORIGINS`. Allows requests with no `Origin` (mobile/curl). Localhost/LAN origins allowed when `NODE_ENV !== 'production'` or `ALLOW_LOCAL_ORIGINS === 'true'`. Allowed headers: `Content-Type, Authorization, X-Shop-Id, Idempotency-Key, Accept`. Disallowed origin returns `403`.
4. `express.json({ limit: '256kb' })`.
5. `apiLimiter` on `/v1`: **300 req / 15 min** (`draft-8` headers).
6. `v1Router` mounted at `/v1`.
7. `errorHandler` (`middleware/errorMiddleware.js`): returns `{ message }` and, when `err.code` is set, `{ error: { code, message, details, requestId } }`. Masks 5xx details in production.

### 6.2 Authentication Middleware (`middleware/authMiddleware.js`)
- `protect` reads `Authorization: Bearer <token>`, validates via `supabaseAuthAdmin.auth.getUser(token)`, and calls `findUserBySupabaseId(supabaseUser.id)` (never links by email).
- Allows unbootstrapped users through on `/me/bootstrap` and `/me` with `req.user.shopId = null`.
- Rejects `deleting`, `revoked`, `inactive`, or `isActive === false` accounts with `401`.
- Attaches `req.supabaseToken`, `req.supabaseUser`, `req.user`, `req.shopId`.
- `attachRequestId` adds `X-Request-Id` to responses.

### 6.3 Complete `/v1` Endpoint Reference

| Method | Path | Auth | Request (Body / Query / Headers) | Response & Implementation Logic |
|---|---|---|---|---|
| `GET` | `/v1/health` | Public | — | `{ status: 'ok', timestamp }` |
| `GET` | `/v1/public/invoices/:token` | Public (30/min) | Token regex `^[A-Za-z0-9_-]{24,128}$` | `Cache-Control: no-store`, `noindex`. Service-role lookup of SHA-256 `token_hash` (410 if missing/revoked/expired). Returns `{ invoiceNumber, issuedOn, currency: 'INR', customer: { name }, shop, items[], payments[], totalPaise, paidPaise, refundedPaise, balancePaise, notes }`. |
| `POST` | `/v1/me/bootstrap` | Bearer | `{ shopName*, displayName?, language?, phone?, address?, upiId?, dailyCapacity? }` | Upserts `profiles`, gets/creates `shops` row (default `daily_capacity: 3`). Returns `{ data: { profile, shop } }`. |
| `GET` | `/v1/me` | Bearer | — | Returns `{ data: { profile, shop } }` (nullable before bootstrap). |
| `PATCH` | `/v1/me` | Bearer | `{ language?, upiId?, dailyCapacity?, name?, phone?, address? }` | Updates `shops` and/or upserts `profiles`. Returns `{ data: { shop } }`. |
| `GET` | `/v1/garment-catalog` | Bearer | — | Lists non-deleted catalog rows ordered by `name` with 900s signed `sample_image_url`. Returns `{ data: { items } }`. |
| `POST` | `/v1/garment-catalog` | Bearer | `{ name*, defaultPricePaise*, measurementFields?, sampleImagePath? }` | Inserts row (`409` on duplicate). Returns `201 { data: { item } }`. |
| `PATCH` | `/v1/garment-catalog/:id` | Bearer | `{ version*, ...fields }` | Optimistic lock update (`409` on mismatch). Returns `{ data: { item } }`. |
| `DELETE` | `/v1/garment-catalog/:id` | Bearer | `{ version? }` | Soft-delete (`deleted_at`). Returns `{ data: { item } }`. |
| `GET` | `/v1/garments` | Bearer | `?status&tag&q&cursor&limit` (1–500, def 50) | Cursor-paginated garment list. Returns `{ data: { garments, nextCursor, hasMore } }`. |
| `POST` | `/v1/garments` | Bearer | `{ orderId*, tagNo*, garmentType*, dueDate*, status?, pricePaise?, liningPaise? }` | Validates enums & non-neg paise. Returns `201 { data: { garment } }`. |
| `GET` | `/v1/garments/:id/conflict` | Bearer | — | Fetches latest non-deleted garment row for conflict resolution. Returns `{ data: { garment } }`. |
| `PATCH` | `/v1/garments/:id` | Bearer | `{ version*, status?, dueDate?, urgent?, hasSample?, pricePaise?, liningPaise?, sampleReturnedAt?, deliveredAt?, notes? }` | Auto-sets/clears `delivered_at` when entering/leaving `delivered`. Returns `{ data: { garment } }` (`409` on conflict). |
| `POST` | `/v1/garments/:id/alteration` | Bearer | `{ dueDate* (YYYY-MM-DD) }` | Increments `alteration_count`, sets `due_date`, resets `status = 'pending'`. Returns `{ data: { garment } }`. |
| `GET` | `/v1/households` | Bearer | `?q&cursor&limit` (1–500, def 100) | Lists families with `memberCount` and `balancePaise` (from `household_balances`). Returns `{ data: { households, nextCursor, hasMore } }`. |
| `POST` | `/v1/households` | Bearer | `{ familyName* (>=2), phone?, address?, area?, id? }` | Creates household. Returns `201 { data: { household } }`. |
| `GET` | `/v1/households/:id` | Bearer | — | Returns `{ data: { household, members, orders, balancePaise } }`. |
| `PATCH` | `/v1/households/:id` | Bearer | `{ version*, familyName?, phone?, address?, area? }` | Optimistic lock update (`409` on conflict). Returns `{ data: { household } }`. |
| `DELETE` | `/v1/households/:id` | Bearer | `{ version? }` | Soft-delete (`deleted_at`). Returns `{ data: { household } }`. |
| `GET` | `/v1/customers` | Bearer | `?q&cursor&limit` (1–500, def 50) | In-memory filter on `name`/`phone`. Returns `{ data: { customers, nextCursor, hasMore } }`. |
| `POST` | `/v1/customers` | Bearer | `{ name* (>=2), phone?, email?, address?, notes? }` | Creates customer. Returns `201 { data: { customer } }`. |
| `GET` | `/v1/customers/:id` | Bearer | — | Returns `{ data: { customer, orders } }` (up to 50 recent active orders). |
| `PATCH` | `/v1/customers/:id` | Bearer | `{ version*, name?, phone?, email?, address?, notes? }` | Optimistic lock update. Returns `{ data: { customer } }`. |
| `DELETE` | `/v1/customers/:id` | Bearer | `{ version? }` | Soft-delete (`deleted_at`). Returns `{ data: { customer } }`. |
| `GET` | `/v1/measurements` | Bearer | `?customerId&garmentType&limit&offset` | Lists measurements (max 500, def 200). Returns `{ data: { measurements } }`. |
| `GET` | `/v1/customers/:id/measurements` | Bearer | `?garmentType` | Lists measurements for one customer. Returns `{ data: { measurements } }`. |
| `POST` | `/v1/customers/:id/measurements` | Bearer | `{ garmentType*, values* (JSON), takenOn? }` | Verifies customer belongs to shop. Returns `201 { data: { measurement } }`. |
| `PATCH` | `/v1/measurements/:id` | Bearer | `{ version*, garmentType?, values?, takenOn? }` | Optimistic lock update. Returns `{ data: { measurement } }`. |
| `DELETE` | `/v1/measurements/:id` | Bearer | `{ version? }` | Soft-delete. Returns `{ data: { measurement } }`. |
| `GET` | `/v1/today` | Bearer | — | IST (`Asia/Kolkata`) open garments grouped into `{ data: { late, today, tomorrow } }`. |
| `GET` | `/v1/calendar/load` | Bearer | `?from=YYYY-MM-DD&to=YYYY-MM-DD` | Active garments ordered by `due_date`, `seq`. Returns `{ data: { garments } }`. |
| `GET` | `/v1/orders` | Bearer | `?customerId&cursor&limit` (1–500, def 50) | Cursor-paginated order list. Returns `{ data: { orders, nextCursor, hasMore } }`. |
| `POST` | `/v1/orders` | Bearer | Header/body `Idempotency-Key`; `{ customerId\|newCustomer, garments[], advancePaise?, advanceMethod?, orderedOn?, notes?, measurementsSnapshot? }` | Calls RPC `create_order_atomic`. Validates `advancePaise <= total`. Returns `201 { data: { order, garments, payment, balancePaise } }`. |
| `GET` | `/v1/orders/:id` | Bearer | — | Parallel fetch of order, payments, garments, active `share_links`, and `garment_photos` (900s signed URLs). Returns `{ data: { order, garments, payments, photos, hasActiveShareLink, balancePaise } }`. |
| `PATCH` | `/v1/orders/:id` | Bearer | `{ version*, customerId?, totalPaise?, notes? }` | Optimistic lock update. Returns `{ data: { order } }`. |
| `POST` | `/v1/orders/:id/cancel` | Bearer | `{ version? }` | Sets `cancelled_at = now` and updates open garments to `cancelled`. Returns `{ data: { order, cancelled: true } }`. |
| `DELETE` | `/v1/orders/:id` | Bearer | `{ version? }` | Soft-deletes order & its active garments. Returns `{ data: { order, deleted: true } }`. |
| `GET` | `/v1/payments` | Bearer | `?limit&from` (max 1000, def 500) | Excludes soft-deleted orders. Returns `{ data: { payments } }`. |
| `POST` | `/v1/orders/:id/payments` | Bearer | `{ kind*, amountPaise*, method? }` | Calls RPC `record_payment_atomic`. Maps `ORDER_NOT_FOUND` → 404, `REFUND_EXCEEDS_PAID`/`OVERPAYMENT` → 409. Returns `201 { data: { payment, balancePaise } }`. |
| `GET` | `/v1/orders/:id/payments` | Bearer | — | Payments ordered by `paid_at desc`. Returns `{ data: { payments } }`. |
| `POST` | `/v1/orders/:id/share-link` | Bearer | — | Generates 32-byte `base64url` token, stores SHA-256 hash. Returns `201 { data: { shareLink, token, url } }`. |
| `DELETE` | `/v1/orders/:id/share-link` | Bearer | — | Revokes most recent active link (`revoked_at = now`). Returns `{ data: { shareLink } }`. |
| `GET` | `/v1/balances` | Bearer | `?limit&offset&onlyPending` (1–200, def 50) | Queries RLS view `order_balances`. Returns `{ data: { balances, total, limit, offset, hasMore } }`. |
| `POST` | `/v1/uploads` | Bearer | `{ bucketName*, fileName*, mimeType*, fileSize*, entityType? }` | Validates bucket, size (1B–10MB), MIME. Generates `${shopId}/${folder}/${uuid}${ext}`. Returns signed upload URL + `path`. |
| `GET` | `/v1/upload/view-url` | Bearer | `?bucket&path` | Enforces allowlist, no `..`, `${shopId}/` prefix. Returns `{ signedUrl, expiresIn: 900 }`. |
| `POST` | `/v1/garments/:id/photos` | Bearer | `{ path*, kind ('cloth'\|'sample'\|'design') }` | Verifies object exists in storage + size/MIME, inserts `garment_photos`. Returns `201 { data: { photo } }`. |
| `GET` | `/v1/photos/:id/url` | Bearer | — | Returns `{ data: { signedUrl, expiresIn: 900, kind } }`. |
| `DELETE` | `/v1/photos/:id` | Bearer | — | Removes file from storage and hard-deletes row. Returns `{ data: { message: 'Photo removed' } }`. |
| `GET` | `/v1/account/export` | Bearer | — | Exports `shop` + all shop rows across 7 tables as JSON. |
| `DELETE` | `/v1/account` | Bearer | `{ confirm: 'DELETE' }` | Calls `supabaseAdmin.auth.admin.deleteUser(req.user.supabaseId)`. Returns `{ data: { deleted: true } }`. |
| `POST` | `/v1/sync/push` | Bearer | `{ mutations[] }` (1–50 items) | Entities (8): `households, garment_catalog, garments, garment_photos, orders, customers, measurements, payments`; ops: `create, update, delete`. Uses `sync_mutations` idempotency (retries if prior `response.applied !== true`), treats duplicate `pkey` on `create` as `applied`, strips protected fields (`syncPolicy.js`), optimistic locking, and persists/logs rejected errors. Returns per-item `applied \| duplicate \| conflict \| rejected`. |
| `GET` | `/v1/sync/changes` | Bearer | `?since=0&limit=500` (max 1000) | Merges changes where `seq > since` across all 8 entities sorted by `seq`. Returns `{ data: { changes, nextSeq, hasMore } }`. |

---

## 7. API Integration — Web App (`apps/web`)

### 7.1 Transport, Auth & Adapters
- **`src/services/api.js`:** Reads `VITE_API_URL`, injects `Authorization: Bearer <access_token>` from `supabase.auth.getSession()`, parses errors into `Error` with `.status` and `.code`. On `401`, refreshes the session once via `supabase.auth.refreshSession()`; if refresh fails, clears `stitchcraft_user` and redirects to `/login`. Exposes `get`, `getPublic`, `post`, `put`, `patch`, `delete`.
- **`src/services/storage.js`:** `uploadToPrivateBucket(bucket, file)` validates ≤10MB → `POST /uploads` → direct `PUT` to `signedUrl` → returns `path`. `getSignedUrl(bucket, path)` calls `GET /upload/view-url`.
- **`src/services/v1Adapters.js`:** Normalizes `/v1` snake_case + paise responses into UI view models (`normalizeCustomer`, `normalizeGarment`, `normalizePayment`, `normalizeOrder`, `normalizePublicInvoice`, `paiseToRupees`, `rupeesToPaise`, `unwrapData`).
- **`src/context/AuthContext.jsx`:** Subscribes to `supabase.auth.onAuthStateChange`, hydrates user via `GET /me`, signs out on `401`, caches in `localStorage` (`stitchcraft_user`).

### 7.2 Web Page / Hook → Endpoint Map

| Page / Hook | Endpoints Called |
|---|---|
| `AuthContext.jsx` | `GET /me`, `POST /me/bootstrap` |
| `Onboarding.jsx` | `POST /me/bootstrap` |
| `Topbar.jsx` | `GET /customers?q=`, `GET /orders`, `GET /upload/view-url` |
| `useDashboard.js` | `GET /today`, `GET /customers`, `GET /orders`, `GET /balances`, `GET /garments?limit=200`, `GET /payments?from=`, `PATCH /garments/:id` |
| `Orders.jsx` | `GET /orders`, `GET /balances`, `GET /customers`, `GET /garments?limit=500`, `PATCH /garments/:id`, `DELETE /orders/:id` |
| `useNewOrder.js` | `GET /customers`, `GET /garment-catalog`, `GET /customers/:id`, `GET /customers/:id/measurements`, `POST /uploads`, `POST /customers`, `POST /orders`, `PATCH /measurements/:id`, `POST /customers/:id/measurements`, `POST /garments/:id/photos` |
| `useOrderDetails.js` | `GET /orders/:id`, `GET /customers/:id`, `GET /upload/view-url`, `POST /orders/:id/payments`, `DELETE /orders/:id`, `POST /orders/:id/cancel`, `POST /orders/:id/share-link`, `DELETE /orders/:id/share-link`, `POST /garments/:id/alteration`, `PATCH /garments/:id`, `PATCH /orders/:id` |
| `EditOrder.jsx` | `GET /orders/:id`, `PATCH /garments/:id`, `PATCH /orders/:id`, `DELETE /orders/:id` |
| `Payments.jsx` | `GET /balances`, `GET /orders`, `GET /customers`, `GET /garments?limit=500`, `POST /orders/:id/payments` |
| `Families.jsx` | `GET /households?q=`, `POST /households` |
| `FamilyDetails.jsx` | `GET /households/:id`, `PATCH /households/:id`, `DELETE /households/:id`, `POST /customers`, `PATCH /customers/:id`, `DELETE /customers/:id` |
| `Customers.jsx` | `GET /customers?q=`, `GET /orders?limit=500`, `POST /customers` |
| `CustomerDetails.jsx` | `GET /customers/:id`, `GET /customers/:id/measurements`, `GET /garment-catalog`, `PATCH /measurements/:id`, `POST /customers/:id/measurements`, `PATCH /customers/:id`, `DELETE /customers/:id` |
| `GarmentCatalog.jsx` | `GET /garment-catalog`, `POST /uploads`, `POST /garment-catalog`, `PATCH /garment-catalog/:id`, `DELETE /garment-catalog/:id` |
| `PublicInvoice.jsx` | `GET /public/invoices/:id` |
| `useProfile.js` | `GET /me`, `PATCH /me`, `POST /uploads`, `GET /upload/view-url`, `GET /account/export`, `DELETE /account` *(unused legacy `POST /auth/account/import-data`)* |

---

## 8. API Integration — Mobile App (`apps/mobile`)

### 8.1 Transport, Auth & Config
- Uses plain `package:http` (no Dio, no centralized HTTP interceptor).
- Attaches `Authorization: Bearer <token>`, `Content-Type: application/json`, and `Idempotency-Key` on outbox/repository mutations.
- Compile-time env via `--dart-define-from-file`: `BACKEND_API_URL`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `WEB_INVOICE_URL`. Release builds reject non-HTTPS `BACKEND_API_URL`.
- `AuthService` persists access token in `FlutterSecureStorage` (`auth_token`, migrating legacy `SharedPreferences` `token`), verifies session user matches `supabase_user_id`, refreshes if expired, and clears local SQLite on logout or shop switch.

### 8.2 Repositories & Services

| Layer | Class | Endpoints Called |
|---|---|---|
| Repository | `AuthRepository` | Wraps `AuthService` (Supabase Auth + `/me/bootstrap`) |
| Repository | `HouseholdRepository` | Offline-first SQLite + `mutation_outbox` for `households` (with member counts & computed balances) |
| Repository | `CustomerRepository` | `GET/POST /customers`, `GET/PATCH/DELETE /customers/:id` |
| Repository | `OrderRepository` | `GET/POST /orders`, `GET/PATCH /orders/:id`, `PATCH /garments/:id`, `DELETE /orders/:id/share-link`, `GET/POST /customers/:id/measurements`, `PATCH /measurements/:id`, `POST /orders/:id/payments` |
| Repository | `LedgerRepository` | `GET/POST /ledger/expenses`, `PUT/DELETE /ledger/expenses/:id` *(legacy)* |
| Service | `ProfileService` | `GET/PATCH /me`, `POST /uploads`, `GET /upload/view-url/profile-images/:path` *(note path shape drift)* |
| Service | `NotificationService` | `POST /notifications/register-device` *(legacy)* |
| Service | `SyncService` | `POST /v1/sync/push`, `GET /v1/sync/changes`, `scheduleAutoSync()`, `resyncAllLocalData()` |

### 8.3 Direct Screen Calls (Bypassing Repositories)
- `dashboard_screen.dart`: `GET /today`, `GET /balances`, `GET /payments`
- `khata_screen.dart`: `GET /orders`, `GET /customers`, `GET /balances?limit=200`, `GET /payments`, `POST /orders/:id/payments`
- `new_order_screen.dart`: `GET /customers`, `GET /garment-catalog`, `GET /customers/:id/measurements`, `POST /uploads`, `POST /orders`, `POST /garments/:id/photos`
- `order_list_screen.dart`: `GET /orders`, `GET /customers`, `GET /garments?limit=500`, `GET /balances`
- `order_details_screen.dart`: `GET /orders/:id`, `GET /customers/:id`, `GET /upload/view-url/maap-images/:path`, `POST /orders/:id/notes`, `POST /orders/:id/payments`, `PATCH /orders/:id`, `POST /orders/:id/share-link`
- `customer_details_screen.dart`: `GET /customers/:id`, `GET /customers/:id/measurements`
- `customer_list_screen.dart`: `GET /customers`
- `invoice_details_screen.dart`: `GET /orders/:id`
- `notifications_screen.dart`: `GET /notifications`, `POST /notifications/mark-read`, `POST /notifications/:id/read`
- `add_measurements_bottom_sheet.dart`: `PATCH /customers/:id`
- `profile_screen.dart`: `PUT /auth/update-password`, `POST /shops`, `PUT /shops/:id`, `DELETE /shops/:id` *(legacy)*
- `shop_settings_screen.dart`: `GET/PATCH /me`, `PUT /shops/:id` *(legacy)*

---

## 9. Dependencies Reference

### 9.1 Backend (`services/api/package.json`)
- `@supabase/supabase-js` `^2.120.1` — PostgreSQL, Auth, Storage
- `express` `^5.2.1` — HTTP framework
- `cors` `^2.8.6` — Allowlist CORS middleware
- `helmet` `^9.0.0` — Security headers
- `express-rate-limit` `^8.7.6` — Rate limiting (`/v1` & public invoice)
- `dotenv` `^18.0.9` — Env loading
- `firebase-admin` `^14.7.0` — Declared (not imported in `/v1` controllers)
- *Dev:* `nodemon` `^3.1.14`

### 9.2 Web (`apps/web/package.json`)
- `react` `^19.3.1`, `react-dom` `^19.3.1` — UI runtime
- `react-router-dom` `^7.18.8` — Client routing
- `@supabase/supabase-js` `^2.120.1` — Auth client
- `tailwindcss` `^4.3.3`, `@tailwindcss/vite` `^4.3.5` — Styling
- `react-icons` `^5.7.0` — Icon sets (`md`, `gi`, `fa`)
- `@vercel/analytics` `^2.0.1` — Analytics
- *Dev:* `vite` `^8.4.5`, `@vitejs/plugin-react` `^6.3.1`, `eslint` `^10.16.0`, `@playwright/test` `^1.66.1`

### 9.3 Mobile (`apps/mobile/pubspec.yaml`)
- **Networking / Auth / Storage:** `http` `^1.2.1`, `supabase_flutter` `^2.16.0`, `flutter_secure_storage` `^11.2.0`, `shared_preferences` `^2.3.5`, `sqflite_sqlcipher` `^3.0.1`, `workmanager` `^0.10.10`, `path_provider` `^2.1.5`, `path` `^1.9.1`, `encrypt` `^5.0.3`, `uuid` `^4.5.1`
- **Firebase / Notifications:** `firebase_core` `^5.1.0`, `firebase_messaging` `^17.0.1`, `flutter_local_notifications` `^23.2.0`, `timezone` `^0.11.2` *(also declared: `firebase_auth`, `cloud_firestore`)*
- **Media / Documents / Device:** `image_picker` `^1.0.7`, `flutter_image_compress` `^2.3.0`, `pdf` `^3.11.1`, `printing` `^6.0.0`, `share_plus` `^13.3.1`, `url_launcher` `^6.3.1`, `speech_to_text` `^7.0.0`, `mobile_scanner` `^7.5.0`, `flutter_contacts` `^2.6.0`
- **UI / Formatting:** `material_ui` `^1.14.0`, `fl_chart` `^1.3.0`, `flutter_animate` `^4.2.0`, `confetti` `^0.8.0`, `intl` `^0.20.2`, `cupertino_icons` `^2.0.0`, `flutter_native_splash` `^2.4.0`, `google_fonts` `^9.0.0`, `provider` `^6.0.0` *(unused)*
- *Dev:* `flutter_test`, `flutter_lints` `^6.0.0`, `flutter_launcher_icons` `^0.14.4`

---

## 10. Configuration, Localization, Security & Testing

### 10.1 Environment Variables

| App | Variable | Notes |
|---|---|---|
| Backend | `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` | Required (`https://` in prod) |
| Backend | `CLIENT_URL` or `ALLOWED_ORIGINS` | Required in prod for CORS |
| Backend | `SUPABASE_PUBLISHABLE_KEY` / `SUPABASE_ANON_KEY` | Used by per-user RLS client |
| Backend | `SUPABASE_DB_SCHEMA` | Defaults to `stitchcraft_v2` |
| Backend | `PORT`, `NODE_ENV`, `ALLOW_LOCAL_ORIGINS`, `UPLOAD_BUCKETS`, `PHOTO_UPLOAD_BUCKET`, `SHARE_LINK_TTL_DAYS`, `PUBLIC_WEB_URL`, `FIREBASE_SERVICE_ACCOUNT` | Optional |
| Web | `VITE_API_URL`, `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` | `envPrefix: ['VITE_', 'NEXT_PUBLIC_']` |
| Mobile | `BACKEND_API_URL`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `WEB_INVOICE_URL` | Passed via `--dart-define-from-file` |

### 10.2 Commands & Tests
- **Backend:** `npm run dev` / `npm start` / `npm test` (`node --test`).
- **Web:** `npm run dev` / `npm run build` / `npm run lint` / `npm test` (6 `node:test` suites covering CSV/SPA config, dashboard charts, formatters, validators, localized validators, WhatsApp) / `npm run test:e2e` (Playwright Chromium).
- **Mobile:** `flutter run --dart-define-from-file=env/dev.json`, `flutter analyze`, `flutter test` (`unit_test.dart`, `widget_test.dart`), `flutter build apk --release --dart-define-from-file=env/prod.json --obfuscate --split-debug-info=build/symbols` (fails if `android/key.properties` is missing).

### 10.3 Localization
- **Web:** Static JSON in `apps/web/src/config/locales/{en,gu,hi}.json`, default `'gu'`, persisted in `localStorage` (`stitchcraft_language`).
- **Mobile:** ARB files in `apps/mobile/lib/l10n/app_{en,gu,hi}.arb`, generated into `lib/core/localization/generated/app_localizations*.dart`, default `'gu'`.

---

## 11. Known Drift, Legacy Endpoints & Technical Debt

1. **Legacy endpoints still referenced on mobile:** `profile_screen.dart` (`PUT /auth/update-password`, `POST /shops`, `PUT /shops/:id`, `DELETE /shops/:id`), `shop_settings_screen.dart` (`PUT /shops/:id`), `LedgerRepository` (`/ledger/expenses`), `NotificationService` (`/notifications/register-device`), `notifications_screen.dart` (`/notifications*`), and `order_details_screen.dart` (`POST /orders/:id/notes`). None of these are mounted in `services/api/src/routes/v1.js`.
2. **Signed URL path mismatch on mobile:** `ProfileService` and `order_details_screen.dart` call `GET /upload/view-url/<bucket>/<path>` whereas `services/api` expects `GET /upload/view-url?bucket=...&path=...`.
3. **Web stubbed/partial features:** `Topbar.jsx` notification handlers are stubbed (no bell rendered); `ProfileTab` save button only toggles edit mode without calling an API; `WIPE` and `IMPORT` show "not available in v1" though `performImport` still references `/auth/account/import-data`.
4. **Role model:** `RoleGuard` on web defines `owner`, `manager`, `staff`, `tailor`, but `AuthContext` currently hardcodes `role: 'owner'`. Mobile maps legacy roles to `owner`.
5. **E2E smoke test drift:** `apps/web/e2e/smoke.spec.js` still asserts heading `'StitchCraft ERP'` and waits for `POST /auth/login` instead of Supabase Auth.
6. **Outdated docs & placeholders:** Root `README.md` and `docs/DATA_MODEL.md` describe an older `public.app_records` design and 5-step mobile order wizard; Android `applicationId` is still `com.example.stitchcraft`.
7. **Unused dependencies:** Backend declares `firebase-admin` (unimported); mobile declares `provider`, `firebase_auth`, `cloud_firestore`, `google_fonts` (unused or superseded by bundled TTFs).
8. **Sync idempotency vs missing parent rows (`23503`):** `services/api/src/controllers/v1/sync.js` returns `duplicate (Mutation already applied)` whenever `sync_mutations.response.applied === true` without verifying the row still exists in the target table. If an order is deleted in Supabase while its `sync_mutations` entry remains, subsequent `payments` pushes fail with `payments_shop_id_order_id_fkey` (`23503`).
9. **Cross-isolate sync race:** `SyncService._isSyncing` is an in-memory static flag per Dart isolate, so foreground sync and the background `Workmanager` isolate can push the same pending outbox batch concurrently.
10. **Local DB version discrepancy:** `local_db_service.dart` opens `stitchcraft_v2.db` at `version: 1` on fresh installs, while its legacy re-key recovery path specifies `version: 9` and `database_tables.dart` defines `upgradeTableStatements[11]`.


---

## 12. Release-Readiness Addendum (2026-12-30)

The following updates supersede earlier sections of this document:

- **Mobile Offline-First & Sync:**
  - Core screens (`customer_details_screen.dart`, `invoice_details_screen.dart`, `order_repository.dart`, `customer_repository.dart`, `ledger_repository.dart`) operate local-first against SQLite + `mutation_outbox`.
  - `SyncService` uses a cross-isolate SQLite lease lock (`sync_lock` table) so foreground and Workmanager background isolates never sync concurrently.
  - `resyncAllLocalData()` preserves failed outbox items, queues tombstones (`deleted_at IS NOT NULL`) as `delete`, includes `measurements` and `garment_photos`, and uses real `version` / `update` operations.
  - `AuthService.logout()` checks `mutation_outbox` and warns before clearing local data; `clearAllData()` also clears `payments`, `households`, `garment_catalog`, `notifications`, `mutation_outbox`, and `sync_lock`.
  - `garment_photos` are soft-deleted (`deleted_at`) so deletions propagate via `/v1/sync/changes`.
- **Role Model:** Single `owner` role only.
- **Money & Order Integrity:**
  - `orders.total_paise` is strictly server-derived from active garments (`PATCH /orders/:id` and `/v1/sync/push` ignore/strip client overrides).
  - `POST /v1/orders/:id/payments` and synced `payments` mutations both execute through idempotent `record_payment_atomic`.
  - `GET /v1/payments` keeps payments from deleted/cancelled orders visible and annotates them (`order_deleted`, `order_cancelled`, `cancel_resolution`).
  - Cancelling an order with received payments requires `cancelResolution` (`refund`, `forfeit`, or `credit`).
  - `DELETE /v1/orders/:id/share-link` revokes **all** active share links for the order.
  - Web public invoices generate UPI QR codes **locally** using the `qrcode` package (zero third-party calls to `api.qrserver.com`).
- **Account Lifecycle & Backup:**
  - `DELETE /v1/account` applies a **30-day grace period** (locks Auth user, revokes share links & device tokens, sets `purge_after_at`); daily cron runs `services/api/scripts/purge_deleted_accounts.js --apply`.
  - `POST /v1/account/import` supports JSON full-shop restore with `dryRun` preview and `skip`/`overwrite` duplicate handling (wired in web `useProfile.js`).
- **Newly Mounted `/v1` Routes:**
  - `GET /v1/ready`
  - `PUT /v1/auth/update-password`, `POST /v1/auth/resend-verification`
  - `POST /v1/shops`, `PUT /v1/shops/:id`, `DELETE /v1/shops/:id`
  - `GET /v1/notifications`, `PUT /v1/notifications/mark-read`, `PUT /v1/notifications/:id/read`
  - `POST /v1/notifications/device-tokens`, `DELETE /v1/notifications/device-tokens/:token`
  - `GET/POST /v1/ledger/expenses`, `PUT/DELETE /v1/ledger/expenses/:id`
  - `POST /v1/account/import`
- **Operations Runbook:** See [PRODUCTION_OPERATIONS.md](PRODUCTION_OPERATIONS.md) for deployment topology, CI/CD, DB constraints/indexes, status transition state machine, backup/restore drill, monitoring/alerts, and maintenance scripts.
