# StitchCraft QA Test Report

## Scope and safety

- Repository: `/home/manthan/Projects/StitchCraft`
- Baseline target: local backend/frontend.
- Local backend status: `http://127.0.0.1:5000/api/status` returned 200.
- `.env.test` is ignored by `.gitignore`.
- Verified `.env.test` is not tracked and `git log --all -- .env.test` contains no entries. Playwright output paths are now ignored, including nested `e2e/.auth/`.
- The prior failed-login Playwright error context locally captured the entered test password. The generated artifact was removed and no such artifact appears in Git history. Rotate `TEST_PASSWORD` before reusing it as a precaution.
- Test credentials were loaded only into the test process and were not stored in test source or report evidence.
- No destructive account actions (delete-all-data, delete-account, shop deletion, or import) were run. One QA-prefixed customer was soft-archived after the cross-shop check.
- Playwright screenshots/traces are disabled for credential-bearing tests. Generated test artifacts were removed.

## Summary

| Area | Pass | Fail | Skipped | Status |
|---|---:|---:|---:|---|
| Backend unit baseline | 172 | 0 | 0 | Passing |
| Backend live integration | 2 (latest local run) | 3 | 0 | Login-dependent checks blocked by local backend Supabase RLS configuration |
| Frontend unit tests | 32 | 0 | 0 | Passing |
| Frontend lint/build | Build passed; 0 lint errors | 0 | 0 | Passing with 15 pre-existing warnings |
| Web Playwright smoke | 2 | 0 | 2 | Public flows passed; credential-based checks skipped pending password rotation |
| Mobile unit/widget | 39 | 0 | 0 | Passing |
| Mobile static analysis | 0 issues | 0 | 0 | Passing |

## Baseline commands and exact results

### Backend

- `cd stitchcraft-backend && npm ci`
  - Exit 0. 246 packages added; 0 vulnerabilities.
- `cd stitchcraft-backend && npm test`
  - Exit 0. 172 tests passed, 0 failed, 0 skipped.
- `cd stitchcraft-backend && npm run test:live` with `API_URL=http://127.0.0.1:5000/api`
  - Exit 0. 5 passed, 0 failed, 0 skipped.
  - Live suite is isolated in `integration/live.js`; it is not part of `npm test` and rejects non-local API URLs.
  - Latest local rerun: 2 passed, 3 failed. Login-dependent tests returned HTTP 500 because the backend connected with a Supabase anon key and RLS rejected writes to `app_records`. The backend startup mode and environment used for that run were not captured, so the exact cause is unconfirmed. No QA customer was created. `.env.test` has no test-only service-role key; do not substitute a production key.

### Frontend

- `cd stitchcraft-frontend && npm ci`
  - Exit 0. 170 packages added; 0 vulnerabilities.
- `cd stitchcraft-frontend && npm run lint`
  - Exit 0. 0 errors, 15 React hook/Fast Refresh/unused-variable warnings.
- `cd stitchcraft-frontend && npm run build`
  - Exit 0. 145 modules transformed; build completed successfully.
- `npm install --save-dev @playwright/test`
  - Exit 0. Playwright dependency installed.
- `npx playwright install chromium`
  - Exit 0. Chromium and headless shell installed.
- `npm run test:e2e`
  - Uses Node `--env-file=../.env.test`; remote WEB_URL/API_URL require `ALLOW_REMOTE_E2E=1`.
  - Login and session-restore tests use an API-created storage state; the dedicated UI login test is the only one that types the password.
  - Command for a credential-free local check: `TEST_EMAIL= TEST_PASSWORD= WEB_URL=http://127.0.0.1:5173 API_URL=http://127.0.0.1:5000/api npm run test:e2e`
  - Final local run with credentials blanked: 2 passed, 2 skipped. The skipped tests are UI login and session restore; rotate the password before running them.
- `cd stitchcraft-frontend && npm run test -- --test-reporter=dot`
  - Exit 0. 32 frontend tests passed, 0 failed.

### Mobile

- `cd stitchcraft-mobile && flutter pub get`
  - Exit 0; dependencies resolved.
- `cd stitchcraft-mobile && flutter analyze`
  - Exit 0; no issues found.
- `cd stitchcraft-mobile && flutter test`
  - Exit 0; all 39 tests passed.

## Module and endpoint inventory

| Module | Existing automated coverage | Status |
|---|---|---|
| Auth/profile/password/shop switching | Backend unit + live login/profile smoke | Partial |
| Shops/partners | Backend unit + live shop-list smoke | Partial |
| Customers | Backend unit + live list/validation and cross-shop get/update/delete smoke | Partial |
| Orders/payments/refunds/share/delegation | Backend unit coverage | Partial |
| Deliveries | Backend unit + live list smoke | Partial |
| Inventory/machines | Backend unit + live list smoke | Partial |
| Karigars/wages | Backend unit + live list smoke | Partial |
| Repairs | Backend unit + live list smoke | Partial |
| Ledger/expenses/transactions | Backend unit + live reads | Partial |
| Staff/roles | Backend unit + live list smoke | Partial |
| Uploads | Unit/security coverage only | Untested live |
| Notifications | Live list smoke | Partial |
| Sync | Backend unit coverage | Partial |
| Public invoice | Backend unit coverage + live unknown-token smoke | Partial |
| Dashboard | Live stats smoke | Partial |
| Reports | Unit validation and timezone boundary tests; live report blocked by local Supabase RLS | Partial |
| Account export/import/wipe | Route inventory only | Untested; destructive actions excluded |
| Web UI | 4 Playwright tests (2 passed, 2 skipped without credentials) | Partial |
| Mobile | 39 unit/widget tests | Partial |

Backend route groups discovered: `/status`, `/health`, `/auth`, `/dashboard`, `/shops`, `/customers`, `/orders`, `/ledger`, `/deliveries`, `/notifications`, `/karigars`, `/machines`, `/inventory`, `/staff`, `/upload`, `/repairs`, `/sync`, `/reports`.

Frontend routes discovered: login, signup, forgot/reset password, public invoice, dashboard, profile, customers, orders, new/edit order, invoices, payments, ledger, deliveries, notifications, karigars, staff, inventory, and wildcard 404.

Mobile routes discovered in `main.dart`: onboarding, auth, role selection, shop setup, dashboard, order wizard, repairs, khata, inventory, karigars, profile, shop hub/settings, notifications, sync status, and my jobs.

## Bug list

### SC-QA-001 — Fixed in this follow-up

- Severity: P1
- Module: Reports
- Endpoint: `GET /api/reports/month-end`
- Steps:
  1. Authenticate with the dedicated TEST shop owner.
  2. Send `GET /api/reports/month-end` with no query parameters.
- Expected: a month-end report for the current month is returned.
- Actual before fix: HTTP 500 with `{"message":"Invalid time value"}`. Root cause was `Number(month) !== undefined`, which is always true for `NaN`.
- Evidence:
  - Route: [reportRoutes.js](/home/manthan/Projects/StitchCraft/stitchcraft-backend/routes/reportRoutes.js:8)
  - Controller: [reportController.js](/home/manthan/Projects/StitchCraft/stitchcraft-backend/controllers/reportController.js:6)
  - Service: [reportService.js](/home/manthan/Projects/StitchCraft/stitchcraft-backend/services/reportService.js:113)
  - Regression tests: [report_service_validation.test.js](/home/manthan/Projects/StitchCraft/stitchcraft-backend/test/report_service_validation.test.js:1)
  - Live test: [live.js](/home/manthan/Projects/StitchCraft/stitchcraft-backend/integration/live.js:39)
- Secrets: response contained no credentials or tokens; Authorization token was redacted and not printed.
- Fix: omitted month now defaults to the current month; invalid month/date ranges return HTTP 400; the controller propagates the client error status. Regression cases cover no parameters, month 13, and an invalid custom date.
- The default year/month now use the `Asia/Kolkata` calendar. A deterministic regression test freezes time at `2026-12-31T20:00:00Z` and expects January 2027, covering the IST month boundary.
- Monthly and date-only custom range bounds use IST midnight/end-of-day instants. A regression test includes an order and payment at 23:30 IST on the end date, excludes records after that date, and checks expense date strings.

### SC-QA-002 — Test-mode detection could bypass the service-role startup check

- Severity: P1
- Module: Backend startup / Supabase configuration
- Steps:
  1. Start the backend with an anon key while an argument or script path contains `test`, or with `NODE_ENV=test`.
  2. Make an API request that writes to `app_records`.
- Expected: backend refuses to start unless configured with a service-role/secret key.
- Actual before hardening: argv substrings, npm lifecycle name, or `NODE_ENV=test` could activate placeholder test mode and skip key validation, allowing startup with an anon key and resulting in RLS failures on writes.
- Fix: placeholder test mode now requires Node's `NODE_TEST_CONTEXT` marker and is disabled in production. Arbitrary argv text, npm lifecycle names, and `NODE_ENV=test` alone do not enable it. Tests verify the marker on Node `v24.21.0`, verify a test-like argv cannot bypass Supabase key validation, and verify `NODE_ENV=test` alone is rejected.
- Evidence: [env.js](/home/manthan/Projects/StitchCraft/stitchcraft-backend/config/env.js:1), [supabase.js](/home/manthan/Projects/StitchCraft/stitchcraft-backend/config/supabase.js:1), [deploy_hardening.test.js](/home/manthan/Projects/StitchCraft/stitchcraft-backend/test/deploy_hardening.test.js:1).
- The prior live-test failure's exact process environment was not captured; this finding is a confirmed startup-safety defect, but not a confirmed cause of that specific run.

## Playwright results

- Before the auth-state setup change, login/session smoke reached the dashboard successfully.
- Final credential-free run passed forgot-password and 404 content assertions; login and session-restore tests were skipped pending password rotation.
- Remote `WEB_URL` without `ALLOW_REMOTE_E2E=1` was rejected before test execution.
- Screenshots and traces are disabled; `.env.test`, Playwright results/reports, and nested auth state are ignored.

## Tenant isolation

- A prior live run logged in both dedicated test accounts; account B was denied read/update/delete access to account A's QA customer and denied `x-shop-id` override.
- The latest live run could not authenticate against app records because the local backend used the anon key. It did not create another QA customer.
- Order, payment, inventory, upload, and invoice mutation-level isolation remain unverified.

## Flaky tests and left-behind data

- No flaky test was observed.
- Playwright test artifacts were cleaned.
- The live suite creates one QA-prefixed customer for cross-shop checks and archives it in a `finally` cleanup.
- Customer deletion is a soft archive, not physical cleanup. The QA customer remains in `app_records` with `isDeleted: true` until the dedicated cleanup query below is run.
- Login/controller behavior may create or update application profiles/shops when an account is not yet present; only dedicated TEST accounts were used.
- Cleanup: after confirming the dedicated test shop ID, inspect the matching archived QA records first:

  ```sql
  SELECT source_id, document->>'name' AS name
  FROM app_records
  WHERE collection = 'customers'
    AND document->>'shopId' = '<TEST_SHOP_ID>'
    AND document->>'name' LIKE 'QA-Cross-Shop-%'
    AND document->>'isDeleted' = 'true';
  ```

  If and only if the result contains only disposable QA rows, physically remove those exact matches:

  ```sql
  DELETE FROM app_records
  WHERE collection = 'customers'
    AND document->>'shopId' = '<TEST_SHOP_ID>'
    AND document->>'name' LIKE 'QA-Cross-Shop-%'
    AND document->>'isDeleted' = 'true';
  ```

  Do not run broad delete-all-data/delete-account/import-data actions without explicit approval.

## What could not be tested

- Full Playwright module flows: not enough endpoint/UI workflow stabilization was completed in this pass.
- Deployed Render/Vercel target: no confirmation was provided and no deployed API was called.
- Real emulator/integration flows: no emulator or physical mobile device was available to this pass.
- Destructive account actions: intentionally excluded.
- Cross-shop mutation attempts: customer GET/PUT/DELETE and shop-header override were verified. Order/payment/inventory/upload/invoice isolation was not run.
- Upload files, real camera/gallery, voice input, push notifications, WhatsApp, and PDF print/share require manual/device coverage.
- Axe accessibility automation was not added.
- Staff-role wrong-role matrix was not exercised with role-specific credentials.
- Web and mobile report tests remain partial until dedicated QA data can be created.

## Recommended next steps

1. Extend cross-shop tests to orders, payments, inventory, uploads, and invoices using QA-prefixed fixtures and guaranteed cleanup.
2. Add owner/manager/karigar/staff accounts and verify route-level permission matrices.
3. Complete backend mutation tests for order stages, payment balances, idempotency, unpaid delivery, stock deduction/restore, and public invoice redaction.
4. Complete Playwright module flows in smaller reliable batches.
5. Run mobile integration tests on a real Android emulator/device.
6. Obtain explicit deployed-target confirmation before any Render/Vercel testing.

Decision: keep `/machines` mounted as an API/backend module. There is no standalone machines route in the current web or mobile route tables, but dashboard stats still carry machine-performance data, so removing the module is not justified by current evidence.
