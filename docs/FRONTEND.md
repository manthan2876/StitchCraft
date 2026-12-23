# Frontend Reference

React web dashboard for StitchCraft. React 19, Vite 8, Tailwind CSS v4, React Router v7, Supabase client, tri-lingual i18n (558 keys). Dev server: `http://localhost:5173`. Production build: `dist/`.

## Setup

```bash
cd stitchcraft-frontend
npm ci
cp .env.example .env
npm run dev      # http://localhost:5173 with HMR
npm run lint     # eslint
npm test         # node --test "test/**/*.test.js"
npm run build    # production build to dist/
npm run preview  # preview production build
```

`.env`:
```
VITE_API_URL=http://localhost:5000/api
VITE_SUPABASE_URL=https://your-project.supabase.co
VITE_SUPABASE_ANON_KEY=your_supabase_publishable_or_anon_key
```

Vite `envPrefix: ['VITE_', 'NEXT_PUBLIC_']` (in `vite.config.js`), so Vercel–Supabase integration public vars (`NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`) are picked up while server secrets (`SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_JWT_SECRET`, `POSTGRES_*`) stay out of the client bundle. Never prefix those secrets with `VITE_`/`NEXT_PUBLIC_`.

## Project structure

```
src/
├── App.jsx              # Route hierarchy + navigation shell
├── main.jsx             # Entry point + Vercel Analytics
├── index.css            # Tailwind v4 imports + theme root
├── pages/               # full-page route components
│   ├── Dashboard.jsx            # stats, charts, recent orders, reminders
│   ├── Orders.jsx               # order list + status filter + search
│   ├── OrderDetails.jsx         # order detail + notes + payment ledger
│   ├── NewOrder.jsx             # 3-step order creation wizard
│   ├── EditOrder.jsx            # edit existing order
│   ├── Customers.jsx            # customer list + search
│   ├── CustomerDetails.jsx      # profile + measurement history
│   ├── Karigars.jsx             # karigar list + performance cards
│   ├── KarigarDetails.jsx       # detail + order history
│   ├── Machines.jsx             # machine registry + maintenance status
│   ├── Inventory.jsx            # inventory / accessories / aster stock
│   ├── Payments.jsx             # payment tracking across orders
│   ├── Ledger.jsx               # income/expense khata + journal + Udhar tab
│   ├── Invoices.jsx             # invoice list
│   ├── InvoiceDetails.jsx       # printable invoice view
│   ├── PublicInvoice.jsx        # /invoice/share/:id guest invoice + UPI QR
│   ├── Delivery.jsx             # delivery tracking & completion
│   ├── StaffManagement.jsx      # team invitation, role assignment, status toggle
│   ├── Notifications.jsx        # in-app shop alerts
│   ├── Profile.jsx              # profile, shop settings, export/import
│   ├── Login.jsx                # login + password toggle
│   ├── Signup.jsx               # shop & owner registration
│   ├── ForgotPassword.jsx       # password recovery email request
│   ├── ResetPassword.jsx        # set new password from recovery link
│   └── NotFound.jsx             # 404
├── features/            # domain hooks + components (dashboard, orders, inventory, ledger, profile)
├── components/common/   # shared atoms (Button, Card, InputField, Modal)
├── components/layout/   # App shell (AppLayout, Sidebar, Topbar)
├── components/specific/ # domain widgets (CustomerList, LedgerRow, MeasurementForm, RecentOrders, StatCard)
├── context/             # AuthContext, ThemeContext, LanguageContext
├── hooks/               # useAuth, useCustomers, useLedger
├── services/            # api.js (fetch client + auth interceptor), supabase.js
├── utils/               # calculations, formatters, formValidators, svgHelpers, translations, validators
├── config/constants.js  # apparel types, order statuses, units
├── config/locales/      # en.json, gu.json, hi.json (558 keys each)
└── styles/              # variables.css, skeuomorphic.css
```

## Routes

| Path | Page | Notes |
|---|---|---|
| `/` | Dashboard | home — stats, charts, recent orders, reminders |
| `/orders` | Orders | list with status filter + search |
| `/orders/:id` | OrderDetails | detail + notes + payment ledger |
| `/new-order` | NewOrder | 3-step wizard (garment, measurements, material/assignment) |
| `/edit-order` | EditOrder | edit existing order |
| `/customers` | Customers | list + search |
| `/customers/:id` | CustomerDetails | profile + measurement history |
| `/karigars` | Karigars | list + performance cards |
| `/karigars/:id` | KarigarDetails | detail + order history |
| `/machines` | Machines | registry + maintenance status |
| `/inventory` | Inventory | stock, aster, thresholds |
| `/payments` | Payments | tracking across orders |
| `/ledger` | Ledger | income/expense, journal, Udhar tab |
| `/invoices` | Invoices | list |
| `/invoices/:id` | InvoiceDetails | printable invoice |
| `/invoice/share/:id` | PublicInvoice | guest invoice, no login, UPI QR |
| `/delivery` | Delivery | tracking & completion |
| `/staff` | StaffManagement | invitation, role assignment, status |
| `/notifications` | Notifications | in-app alerts |
| `/profile` | Profile | profile, shops, settings, export/import |
| `/login` | Login | password visibility toggle |
| `/signup` | Signup | shop & owner registration |
| `/forgot-password` | ForgotPassword | recovery email |
| `/reset-password` | ResetPassword | new password from recovery link |

Order status progression: `Incoming → Measuring → Cutting → Stitching → Checking → Ready → Delivered → Cancelled`.

## Key workflows

**New Order wizard** — Step 1 garment details (category, price, delivery deadline, urgency); Step 2 measurements (shirt/pant/custom + maap photo upload); Step 3 material & assignment (fabric, astar lining, karigar).

**Public invoice** — `/invoice/share/:token` calls backend `GET /api/orders/public/:token`. Resolves by opaque share token with expiry/revocation; strips wholesale costs, profit margins, karigar assignments; shows customer-facing items, balance, shop UPI QR; friendly message for invalid/revoked tokens.

**Khata & Udhar** — financial summary (sales, fabric profit, expenses, net profit), chronological journal, order transaction ledger, category expenses. Udhar tab lists customers with outstanding balances, total due, order counts, one-click WhatsApp reminder.

**Staff & roles** — Owner/Manager can list team (roles `owner`, `manager`, `staff`, `karigar`), invite members, toggle active status, assign roles (owner-only), unlink members.

**Profile & shop hub** — profile tab, shop info/shops tab (switch active shop, create shop, edit UPI/GSTIN/logo/prefix), settings tab, change password, data export as JSON, import with conflict checking, account deletion.

## i18n

`LanguageContext` with `useLanguage()` hook and `t('key')`. 558 synchronized keys across `src/config/locales/en.json`, `gu.json`, `hi.json`. Runtime language switching via globe picker in top bar. Locales: English, Hindi, Gujarati.

## Theming

`ThemeContext` — dark/light mode toggle.

## Validation & security

`src/utils/formValidators.js` — ReDoS-safe deterministic regexes; email ≤254 chars (RFC 5321); phone 10–15 digits; password ≥6; numeric/range checks for prices, quantities, measurements. Session tokens managed via Supabase Auth session state — no raw credential persistence in `localStorage`.

## Services

`src/services/api.js` — fetch-based API client with auth interceptor (attaches `Authorization: Bearer`). `src/services/supabase.js` — Supabase client + signed URL helper for media.

## Tests

`test/form_validators.test.js` — form input validation + ReDoS safety. `test/formatters.test.js` — currency (INR) + date formatting. Run `npm test`. E2E: `npm run test:e2e` (Playwright, requires `../.env.test`).

No OpenAPI spec or component storybook exists in the repo; this reference is derived from source.
