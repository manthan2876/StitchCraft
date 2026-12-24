# 🌐 StitchCraft Frontend

React web dashboard for the StitchCraft tailor shop management platform. Built with React 19, Vite 8, and TailwindCSS v4, featuring order management, customer tracking, measurements, karigar/machine monitoring, payments, khata ledger, and analytics.

---

## 🛠️ Tech Stack

| Layer | Technology |
|---|---|
| Framework | React 19.3.1 |
| Build Tool | Vite 8.3.5 |
| Styling | TailwindCSS v4.3.3 (via `@tailwindcss/vite`) |
| Routing | React Router DOM v7.18.5 |
| Icons | `react-icons` 5.7.0 |
| Storage & Auth | Supabase Client (`@supabase/supabase-js` 2.118.0) |
| Analytics | `@vercel/analytics` 2.0.1 |
| Validation | Form validators with safe non-backtracking regexes (`src/utils/formValidators.js`) |
| Testing | Node.js native test runner (`node --test`) for unit and validation suites |
| i18n | Tri-lingual `LanguageContext` with 558 synchronized translation keys (English, Hindi, Gujarati) |
| Theme | Custom `ThemeContext` (Dark / Light mode) |

---

## 📂 Project Structure

```text
stitchcraft-frontend/
├── src/
│   ├── pages/                    # Full-page route components
│   │   ├── Dashboard.jsx         # Home — stats, charts, recent orders, reminders
│   │   ├── Orders.jsx            # Order list with status filter + search
│   │   ├── OrderDetails.jsx      # Order detail view + notes + payment ledger
│   │   ├── NewOrder.jsx          # 3-step order creation wizard
│   │   ├── EditOrder.jsx         # Edit existing order
│   │   ├── Customers.jsx         # Customer list + search
│   │   ├── CustomerDetails.jsx   # Customer profile + measurement history
│   │   ├── Karigars.jsx          # Karigar list + performance cards
│   │   ├── KarigarDetails.jsx    # Karigar detail + order history
│   │   ├── Machines.jsx          # Machine registry & maintenance status
│   │   ├── Inventory.jsx         # Inventory / accessories / aster stock
│   │   ├── Payments.jsx          # Payment tracking across orders
│   │   ├── Ledger.jsx            # Income & expense khata ledger with journal & Udhar tab
│   │   ├── Invoices.jsx          # Invoice list
│   │   ├── InvoiceDetails.jsx    # Full printable invoice view
│   │   ├── PublicInvoice.jsx     # Shareable guest invoice (/invoice/share/:id) with UPI QR
│   │   ├── Delivery.jsx          # Delivery tracking & completion
│   │   ├── StaffManagement.jsx   # Team member invitation, role assignment & status toggle
│   │   ├── Notifications.jsx     # In-app shop alerts
│   │   ├── Profile.jsx           # User profile, shop settings (UPI, GST, logo), export/import
│   │   ├── Login.jsx             # User login with password visibility toggle
│   │   ├── Signup.jsx            # Shop & owner registration
│   │   ├── ForgotPassword.jsx    # Request password recovery email
│   │   ├── ResetPassword.jsx     # Set new password from recovery link
│   │   └── NotFound.jsx          # 404 fallback page
│   │
│   ├── features/                 # Modular feature domains
│   │   ├── dashboard/
│   │   │   ├── hooks/            # useDashboard.js
│   │   │   └── components/       # DashboardCalendar, PerformanceTracker, RemindersPanel, WeeklyStitchingChart
│   │   ├── orders/
│   │   │   ├── hooks/            # useOrderDetails.js, useNewOrder.js
│   │   │   └── components/       # PaymentModal.jsx, DeleteOrderModal.jsx
│   │   ├── inventory/
│   │   │   ├── hooks/            # useInventory.js
│   │   │   └── components/       # InventoryModal.jsx, InventoryDeleteModal.jsx
│   │   ├── ledger/
│   │   │   └── components/       # PendingBalancesTab.jsx (Udhar dues + WhatsApp reminders)
│   │   └── profile/
│   │       ├── hooks/            # useProfile.js (settings, shops, export/import, password)
│   │       └── components/       # ProfileTab, SettingsTab, ShopInfoTab, ChangePasswordTab,
│   │                             # ShopModal (UPI, GST, prefix, logo), DeleteShopModal, DataConflictModal,
│   │                             # PrivacyActionConfirmModal, DeletionReasonModal
│   │
│   ├── components/
│   │   ├── common/               # Shared atoms (Button, Card, InputField, Modal)
│   │   ├── layout/               # App shell (AppLayout, Sidebar, Topbar)
│   │   └── specific/             # Domain widgets (CustomerList, LedgerRow, MeasurementForm, RecentOrders, StatCard)
│   │
│   ├── context/                  # React context providers
│   │   ├── AuthContext.jsx       # Supabase session & user profile state
│   │   ├── ThemeContext.jsx      # Dark / light mode toggle
│   │   └── LanguageContext.jsx   # i18n — EN / HI / GU translations
│   │
│   ├── hooks/                    # Reusable React hooks
│   │   ├── useAuth.js            # Auth context consumer
│   │   ├── useCustomers.js       # Customer data management
│   │   └── useLedger.js          # Ledger & financial calculations
│   │
│   ├── services/
│   │   ├── api.js                # Fetch-based API client with auth interceptor
│   │   └── supabase.js           # Supabase client + signed URL helper
│   │
│   ├── utils/
│   │   ├── calculations.js       # Financial & measurement math helpers
│   │   ├── formatters.js         # formatCurrency (₹ INR) & formatDate helpers
│   │   ├── formValidators.js     # Field validation rules (ReDoS-safe email, phone, bounds)
│   │   ├── svgHelpers.js         # SVG asset helpers
│   │   ├── translations.js       # Dictionary translations
│   │   └── validators.js         # Schema validation helpers
│   │
│   ├── config/
│   │   ├── constants.js          # Apparel types, order statuses, units
│   │   └── locales/              # en.json, gu.json, hi.json
│   │
│   ├── styles/                   # Design system tokens & skeuomorphic accents
│   │   ├── variables.css
│   │   └── skeuomorphic.css
│   │
│   ├── App.jsx                   # Route hierarchy and navigation shell
│   ├── main.jsx                  # Application entry point with Vercel Analytics
│   └── index.css                 # TailwindCSS v4 imports & theme root
│
├── test/                         # Native Node.js test runner suites
│   ├── form_validators.test.js   # Form input validation rules & ReDoS safety
│   └── formatters.test.js        # Currency (INR) and date formatting
│
├── eslint.config.js              # ESLint configuration
└── vite.config.js                # Vite configuration with TailwindCSS plugin
```

---

## 🚀 Setup & Commands

### 1. Install dependencies

```bash
npm ci
```

### 2. Configure `.env`

Copy `.env.example` or create `.env`:

```bash
cp .env.example .env
```

Ensure `.env` contains:

```env
# Backend API URL
VITE_API_URL=http://localhost:5000/api

# For production, point to the Render backend:
# VITE_API_URL=https://stitchcraft-backend.onrender.com/api

# Supabase (for authentication and media uploads)
VITE_SUPABASE_URL=https://your-project.supabase.co
VITE_SUPABASE_ANON_KEY=your_supabase_publishable_or_anon_key
```

### 3. Run

```bash
npm run dev       # Start development server with HMR (http://localhost:5173)
npm run lint      # Run ESLint across code files
npm test          # Run frontend unit tests (form validators, formatters)
npm run build     # Compile production build to dist/
npm run preview   # Preview production build locally
```

---

## 🛡️ Form Validation & Security

Frontend form inputs are validated using [`src/utils/formValidators.js`](./src/utils/formValidators.js):
- **Email Validation**: Protected against Polynomial ReDoS using deterministic regular expressions and an RFC 5321 length check (`<= 254` characters).
- **Phone Validation**: Validates Indian and international mobile numbers (10 to 15 digits).
- **Password Strength**: Minimum 6 characters required.
- **Numeric & Range Checks**: Validates prices, quantities, and measurement dimensions.
- **Sensitive Data Storage**: Session tokens are managed securely through Supabase Auth's session state, avoiding raw credential persistence in `localStorage`.

---

## 🔑 Key Pages & Workflows

### Dashboard (`/dashboard`)
- Revenue statistics, active orders by production stage, upcoming delivery deadlines.
- Interactive calendar, weekly stitching activity chart, artisan performance tracker, and reminder feed.
- Quick action shortcuts (New Order, Add Karigar, View Khata).

### Orders Pipeline (`/orders`)
- Table and card views with live search (order ID, customer, apparel).
- Production status progression: **Incoming → Measuring → Cutting → Stitching → Checking → Ready → Delivered → Cancelled**.
- Quick status change dropdown and filtering.

### Order Details (`/orders/:id`)
- Garment specifications, fabric, assigned karigar, machine, and aster requirements.
- Customer measurements snapshot and maap (measurement) image preview.
- Payment tracker with balance calculator and payment modal.
- Internal timestamped order notes timeline.

### New Order Wizard (`/new-order`)
A streamlined 3-step creation wizard:
- **Step 1 — Garment Details**: Apparel category, pricing, delivery deadline, urgency flag.
- **Step 2 — Measurements**: Shirt, pant, or custom measurements + maap photo upload.
- **Step 3 — Material & Assignment**: Fabric type, astar (lining) assignment, karigar assignment.

### Public Invoice (`/invoice/share/:token`)
- Shareable client-facing invoice link requiring no login (invokes backend `GET /api/orders/public/:token`).
- Resolves strictly by opaque guest share token (enforcing expiry and revocation).
- Strips internal wholesale costs, profit margins, and artisan assignments to present only customer-facing line items and balance.
- Dynamically generates and displays a UPI payment QR code using the shop's configured UPI VPA for instant customer payment.
- Handles invalid or revoked tokens with a friendly expiration message.

### Staff & Role Management (`/staff`)
- Displays team members and active assignments across four roles: **Owner**, **Manager**, **Staff**, and **Karigar**.
- Shop owners can invite team members by email or phone, assign specific permissions, toggle active status, or unlink members.
- Visual status badges and deletion confirmation modals prevent accidental access revocation.

### Khata Ledger & Udhar Recovery (`/ledger`)
- Financial summary: total sales, fabric profit, shop expenses, and net profit.
- Chronological journal entries (running cash book).
- Order transaction ledger and category-based expense management.
- **Pending Balances (Udhar) Tab**: Comprehensive ledger of customers with outstanding balances, showing total due, order counts, and a one-click WhatsApp payment reminder generator.

### Password Recovery (`/forgot-password` & `/reset-password`)
- Request password reset recovery links sent securely to registered email addresses.
- Handles Supabase recovery sessions and allows updating credentials with real-time validation and password visibility toggles.

### Profile & Shop Hub (`/profile`)
- **Profile Tab**: Update personal contact information and avatar.
- **Shop Info & Shops Tab**: Switch active shop branches, create new shops, or edit shop configuration.
- **Shop Settings (Customization)**: Configure custom invoice numbering prefix (e.g., `INV`, `SC`), GSTIN identification number, shop logo URL, and UPI ID (VPA).
- **Settings Tab**: Customizable dashboard widgets.
- **Change Password Tab**: Password updates with verification checks and visibility toggles.
- **Data Privacy & Portability**: Export all shop data as JSON, import data with conflict checking (`DataConflictModal`), and account deletion workflows.

---

## 🌍 Internationalization

StitchCraft features full tri-lingual localization across the entire web application:
- **English** (`en`)
- **Hindi** (`hi`)
- **Gujarati** (`gu`)

All 558 translation keys are synchronized across [`src/config/locales/`](./src/config/locales/) (`en.json`, `gu.json`, `hi.json`) and loaded through [`src/context/LanguageContext.jsx`](./src/context/LanguageContext.jsx). Real-time language switching is available via the globe picker in the top bar. Use the `useLanguage` hook:

```jsx
const { t } = useLanguage();
return <button>{t('saveDetails')}</button>;
```

---

## 🚢 Deployment (Vercel)

The repository root includes [`vercel.json`](../vercel.json) configuring the frontend build command (`npm ci && npm run build`) and `stitchcraft-frontend/dist` output directory.

### Option A: Vercel + Supabase Marketplace Integration (Recommended)
When your Supabase project is integrated with your Vercel project, Vercel automatically injects:
- Client-safe public vars: `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY` (or `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_*`)
- Server-only vars (excluded from Vite client builds): `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_JWT_SECRET`, `POSTGRES_*`

[`vite.config.js`](./vite.config.js) sets `envPrefix: ['VITE_', 'NEXT_PUBLIC_']`, so the frontend automatically picks up the integration's `NEXT_PUBLIC_SUPABASE_*` variables while keeping `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_JWT_SECRET`, and `POSTGRES_*` out of the browser bundle. You only need to configure:

```text
VITE_API_URL=https://stitchcraft-backend.onrender.com/api
```

### Option B: Manual Environment Variables
If not using the Vercel–Supabase integration, set all three variables in Vercel Project Settings:

```text
VITE_API_URL=https://stitchcraft-backend.onrender.com/api
VITE_SUPABASE_URL=https://your-project.supabase.co
VITE_SUPABASE_ANON_KEY=your_supabase_publishable_or_anon_key
```

> Never prefix `SUPABASE_SERVICE_ROLE_KEY` or `SUPABASE_JWT_SECRET` with `VITE_` or `NEXT_PUBLIC_`.
