# 🧵 StitchCraft

[![CI](https://github.com/manthan2876/StitchCraft/actions/workflows/ci.yml/badge.svg)](https://github.com/manthan2876/StitchCraft/actions/workflows/ci.yml)
[![CodeQL](https://github.com/manthan2876/StitchCraft/actions/workflows/codeql.yml/badge.svg)](https://github.com/manthan2876/StitchCraft/actions/workflows/codeql.yml)

StitchCraft is a full-stack, multi-tenant tailor shop management platform designed for Indian masterji shops and boutiques. It unifies customer profiles, custom measurements, order workflows, karigar (artisan) performance, fabric/aster inventory, payments, delivery tracking, staff and role management, udhar / pending balance recovery, and the khata ledger across a web dashboard and a Flutter mobile app with tri-lingual localization (English, Gujarati, Hindi).

## Repository layout

| Component | Technology | Directory |
|---|---|---|
| **Backend API** | Node.js 22, Express v5, Supabase PostgreSQL, Supabase Auth/Storage, Helmet, multi-tier rate limiting | [`stitchcraft-backend/`](./stitchcraft-backend/) |
| **Web Dashboard** | React 19, Vite 8, Tailwind CSS v4, React Router v7, Supabase client, tri-lingual i18n | [`stitchcraft-frontend/`](./stitchcraft-frontend/) |
| **Mobile App** | Flutter, Dart, Supabase Auth, encrypted SQLite (`sqflite_sqlcipher`), Workmanager, WhatsApp, PDF, tri-lingual i18n | [`stitchcraft-mobile/`](./stitchcraft-mobile/) |
| **Database** | PostgreSQL migrations (document store `app_records` + typed domain tables, RLS enabled) | [`supabase/`](./supabase/) |

The backend manages authentication, password recovery, business logic, tenant isolation (`shopId`), multi-role access control (`owner`, `manager`, `karigar`, `staff`), shop staff invitation, udhar balance aggregation, and transactional database mutations.

The web dashboard offers an administrative workspace with real-time analytics, staff management, udhar recovery with WhatsApp reminders, shop branding & invoice configuration (UPI QR, GSTIN, invoice prefixes), a 3-step order wizard, sanitized tokenized guest public invoices, full i18n (`en`, `gu`, `hi`), and data export/conflict-checked import tools.

The mobile app provides workshop-floor tracking, a 5-step order creation wizard with voice notes, an offline AES-encrypted khata ledger, udhar balances with one-tap WhatsApp reminders, cloud sync status monitor, role selection, periodic background sync every 15 minutes via Workmanager, direct customer WhatsApp updates, and PDF receipt printing.

## 📖 Documentation set

| Document | Purpose |
|---|---|
| [`docs/ARCHITECTURE.md`](./docs/ARCHITECTURE.md) | System architecture, data flows, validation pipeline, security boundaries |
| [`docs/DEVELOPMENT.md`](./docs/DEVELOPMENT.md) | Local setup, environment config, dev workflow, coding conventions, PR guidelines |
| [`docs/BACKEND.md`](./docs/BACKEND.md) | Backend API reference, routes, auth, validation, rate limits |
| [`docs/FRONTEND.md`](./docs/FRONTEND.md) | Frontend pages, components, contexts, hooks, i18n |
| [`docs/MOBILE.md`](./docs/MOBILE.md) | Mobile app architecture, features, offline/sync, build & release |
| [`docs/DATA_MODEL.md`](./docs/DATA_MODEL.md) | Database schema, collections, relationships, migration notes |
| [`docs/DEPLOYMENT.md`](./docs/DEPLOYMENT.md) | Render backend + Vercel frontend deployment |
| [`docs/TESTING.md`](./docs/TESTING.md) | Test strategy, commands, coverage gaps |
| [`docs/TROUBLESHOOTING.md`](./docs/TROUBLESHOOTING.md) | Troubleshooting and FAQ |
| [`docs/SECURITY_ENV.md`](./docs/SECURITY_ENV.md) | Security expectations and environment variables |
| [`docs/GAPS.md`](./docs/GAPS.md) | Known gaps, assumptions, and recommended follow-ups |

Existing project-level documents: [`CONTRIBUTING.md`](./CONTRIBUTING.md), [`SECURITY.md`](./SECURITY.md), [`CHANGELOG.md`](./CHANGELOG.md).

## 🚀 Quick start

### Prerequisites

- **Node.js**: `v22.x` or newer and npm
- **Flutter SDK**: compatible with the Dart constraint in [`stitchcraft-mobile/pubspec.yaml`](./stitchcraft-mobile/pubspec.yaml) (sdk `^3.10.7`)
- **Supabase project**: configured with PostgreSQL, Auth, and Storage

### 1. Backend (`stitchcraft-backend`)

```bash
cd stitchcraft-backend
npm ci
cp .env.example .env
# edit .env with your Supabase service-role key and URL
npm run dev      # server on http://localhost:5000
npm test         # backend test suites (57 tests across 18 suites)
```

### 2. Web Dashboard (`stitchcraft-frontend`)

```bash
cd stitchcraft-frontend
npm ci
cp .env.example .env
# edit .env with VITE_API_URL and Supabase client keys
npm run dev      # Vite dev server on http://localhost:5173
npm test         # form validator + formatter tests
npm run build    # production build to dist/
```

### 3. Mobile App (`stitchcraft-mobile`)

```bash
cd stitchcraft-mobile
cp env/env.example.json env/dev.json
cp lib/firebase_options.dart.example lib/firebase_options.dart
flutter pub get
flutter run --dart-define-from-file=env/dev.json
flutter test     # unit and widget tests
```

Release builds require `android/key.properties` and a production keystore; see [`docs/MOBILE.md`](./docs/MOBILE.md).

## 🧪 Verification before a PR

Run these locally for every module you changed (same checks CI runs):

```bash
# Backend
(cd stitchcraft-backend && npm ci && npm test && find . -name node_modules -prune -o -type f -name '*.js' -print0 | xargs -0 -n1 node --check)

# Frontend
(cd stitchcraft-frontend && npm ci && npm run lint && npm test && npm run build)

# Mobile
(cd stitchcraft-mobile && cp env/env.example.json env/dev.json && cp lib/firebase_options.dart.example lib/firebase_options.dart && flutter pub get && flutter analyze && flutter test)
```

## 🔒 Security

Secrets must never be committed. Store them in local ignored files (`.env`, Firebase config files, keystores). Report vulnerabilities via GitHub Private Vulnerability Reporting — see [`SECURITY.md`](./SECURITY.md).

## 📄 License

No license has been declared for this repository. Do not redistribute or reuse the source without permission from the project owner.
