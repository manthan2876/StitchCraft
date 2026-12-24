# Testing & Debugging Guide

## Test strategy

Three independently tested modules; no cross-module or end-to-end test suite is wired into CI beyond each module's own checks.

### Backend — `stitchcraft-backend/`

Runner: Node.js native test runner (`node --test`), ESM.
- 57 tests across 18 suites in `test/`:
  - `financial_integrity.test.js` — payment idempotency, duplicate prevention, refund logging
  - `idempotency_and_inventory.test.js` — order/customer idempotency, single-fire inventory deduction
  - `ledger_and_expenses.test.js` — ledger aggregation & balances
  - `order_lifecycle.test.js` — order status transitions & financial math
  - `pending_balances.test.js` — Udhar aggregation & WhatsApp reminders
  - `public_invoice_hardening.test.js` — opaque token enforcement, sensitive data stripping
  - `security_and_scoping.test.js` — auth, reset password, rate limiting, input validation
  - `shop_isolation.test.js` — multi-tenant cross-shop boundaries
  - `staff_management.test.js` — multi-role policies & staff assignment
- Command: `npm test`
- Syntax check: `find . -name node_modules -prune -o -type f -name '*.js' -print0 | xargs -0 -n1 node --check`
- Live tests: `npm run test:live` (`node --test integration/live.js`)

Tests use mock `req`/`res` objects and import middleware/services directly; they do not spin up an HTTP server against a real Supabase instance (except `integration/live.js`, not inspected for configuration).

### Frontend — `stitchcraft-frontend/`

Runner: Node.js native test runner (`node --test "test/**/*.test.js"`).
- `test/form_validators.test.js` — form input validation + ReDoS safety
- `test/formatters.test.js` — currency (INR) + date formatting
- Command: `npm test`
- Lint: `npm run lint` (eslint)
- Build validation: `npm run build`
- E2E: `npm run test:e2e` (Playwright, `node --env-file=../.env.test ./node_modules/@playwright/test/cli.js test`)

### Mobile — `stitchcraft-mobile/`

Runner: Flutter test (`flutter_test`).
- `test/unit_test.dart` — AppTheme tokens & contrast (48 dp touch target, WCAG 4.5:1), phone normalization, env validation (HTTPS-in-release rule), INR currency formatting (lakh/crore), user role parsing/gates, WhatsApp message formatting, ThemeService persistence
- `test/widget_test.dart` — NeoCard, SyncIndicator, `CreateRepairTicketSheet` (input, back button, focused TextField), dashboard weekly-graph isolation (own vs outsourced tailor payments), login/signup validation flows, verify-email sheet, khata FAB, notifications bell absence, settings/shop hub back button, language switching
- Command: `flutter test`
- Static analysis: `flutter analyze` (CI uses `--no-fatal-infos` so Flutter 3.50 `material.dart` deprecation info notices are non-fatal; warnings/errors fatal)

## Coverage gaps (known)

- No HTTP-level integration tests against a running backend (no test server harness).
- No mobile device/backend validation: Firebase notifications, Workmanager execution, API contracts, release signing not covered by tests.
- No frontend e2e smoke suite wired into CI (`test:e2e` exists but requires `.env.test`).
- No test coverage reports/thresholds configured.
- No performance/load tests.

## Debugging

### Backend

- Start with `npm run dev` (nodemon hot-reload).
- `server.js` logs `Server running in <mode> mode on port <port>`; startup failures log `Server startup failed: <message>` and exit code 1.
- `authMiddleware` logs `Auth middleware error:` on token validation failure.
- `SupabaseModel` logs/query metrics via `queryMetrics` service (`recordQueryMetric` per load: collection, operation, duration, resultCount, pushedFilters, hasTenantPredicate).
- Graceful shutdown logs `Received <signal>, shutting down gracefully...`.
- Rate-limit and validation failures return structured JSON (`{message, errors}`) with 400/429 statuses.

### Frontend

- Vite dev server on `localhost:5173` with HMR.
- ESLint via `npm run lint`.
- `vite.config.js` dev server: host `127.0.0.1`, HMR on `ws://localhost:5173`.
- Browser DevTools for React component inspection; Supabase client logs depend on client configuration.

### Mobile

- `flutter analyze` for static issues.
- `flutter test` for unit/widget failures.
- Firebase/Workmanager/notification init failures are logged at startup and do not prevent launch.
- `SyncStatusScreen` exposes offline queues, last sync timestamps, and failed mutation details for sync debugging.
- Local DB encryption failures raise explicit errors (database preserved, no silent recreation).

## Common debug commands

```bash
# Backend
cd stitchcraft-backend && npm run dev          # dev server
cd stitchcraft-backend && npm test             # test suites
cd stitchcraft-backend && npm run seed         # seed demo data

# Frontend
cd stitchcraft-frontend && npm run dev         # dev server
cd stitchcraft-frontend && npm run lint        # eslint
cd stitchcraft-frontend && npm test            # unit tests

# Mobile
cd stitchcraft-mobile && flutter analyze       # static analysis
cd stitchcraft-mobile && flutter test          # unit + widget tests
cd stitchcraft-mobile && flutter run --dart-define-from-file=env/dev.json
```

## Unverified

- Test coverage percentages not measured.
- `integration/live.js` backend live-test requirements (env, Supabase) not inspected.
