# StitchCraft implementation status

Updated: 23 Dec 2026

## Implemented in this pass

### Phase 0 safety fixes

- `services/api/config/syncPolicy.js`
  - Removes tenant, ownership, audit, and auth fields from every sync payload, including nested objects and arrays.
  - Keeps the device-generated `id` and the client's `base_version` for conflict detection.
  - Requires the shop owner for shop-settings updates through sync; other roles receive a per-mutation `FORBIDDEN` rejection.
- `services/api/controllers/syncController.js`
  - Applies the sanitizer before every sync operation.
  - Rejects missing shop records instead of silently succeeding.
  - Shop updates now use only the sanitized fields.
- `services/api/test/phase8_sync_policy.test.js`
  - Covers nested protection, non-object payloads, and owner-only shop updates.
- `services/api/config/userResolver.js`
  - Resolves application profiles by Supabase user ID only.
  - Auto-creates an owner profile and shop by ID for first login; no email linking.
- `services/api/controllers/authController.js`
  - Login and registration no longer fall back to email. Registration looks up by Supabase ID.
- `services/api/middleware/authMiddleware.js`
  - Protected routes no longer link a missing profile by email.
- `services/api/scripts/backfill_supabase_ids.js`
  - Dry-run by default; `--apply` links existing profiles to Supabase users by email after review.
  - Run before deploying the strict auth change. It does not modify Supabase users.
- `services/api/controllers/uploadController.js`
  - Upload URL requests now require a valid bucket, MIME type, positive size, and active shop.
  - Added `validateUploadRequest` and tests for missing/invalid fields and the 10 MB limit.
- `services/api/test/phase4_authorization_security.test.js`
  - Added upload request validation coverage.

### Phase 1 schema foundation

- `supabase/migrations/20261223000000_stitchcraft_v2_garment_schema.sql`
  - New `stitchcraft_v2` schema with profiles, shops, customers, orders, garments, measurements, garment_photos, payments, share_links, and sync_mutations.
  - Money in paise, status checks, composite tenant foreign keys, unique active tags, seq/version triggers, balances view, indexes, RLS, and grants.
  - `supabase/tests/rls/garments_rls.sql` contains pgTAP smoke assertions for table privileges, payments insert-only behavior, sync mutation response updates, and the balance view. It is not a full fixture-based RLS matrix.
  - `bump_seq` now allocates a globally unique per-shop cursor from `shops.change_seq`, so `/v1/sync/changes?since=<seq>` can use a single cursor across tables. `sync_mutations` has an update grant/policy for recording responses, and `order_balances` is granted to authenticated users.
  - Not applied. Review and apply through Supabase CLI/staging before any API switch.

### Authentication and backfill

- Auth middleware and resolver now derive the tenant from the Supabase user/profile ID only; `X-Shop-Id` and client-supplied shop IDs are ignored.
- Email verification resolves by `supabaseId` only and creates an owner profile/shop if missing; the email fallback was removed. Registration still supports a direct Supabase session or email/password bootstrap, but stores and resolves by Supabase ID.
- `scripts/backfill_supabase_ids.js` dry-runs by default, links confirmed Supabase users to existing app profiles by email, reports conflicts/missing/unverified profiles, and requires `--apply`. It has not been run.
- Remaining: run the backfill dry run, review output, apply, then verify login/verification for existing and new users.

### Phase 2 API v1 foundation

- `routes/v1.js` and `server.js` mount `/v1` beside `/api`, with request IDs, auth, and rate limiting.
- `controllers/v1/meController.js` implements `POST /v1/me/bootstrap`, `GET/PATCH /v1/me`.
- `controllers/v1/garmentsController.js` implements list/create/patch/conflict with optimistic `version`/DB `seq` concurrency and strict field validation.
- `controllers/v1/ordersController.js` implements order creation with garments and advance, order detail, and optimistic patch.
- `controllers/v1/paymentsController.js` implements advance/payment/refund with overpayment and refund-safe balance checks.
- `controllers/v1/sync.js` implements batch push (max 50, duplicate handling, allow-listed fields, version conflicts/tombstones) and cursor-based changes with tombstones.
- `controllers/v1/photosController.js` implements short-lived signed photo URLs and deletion scoped to the caller's shop.
- `config/supabase.js` adds per-user Supabase clients using `SUPABASE_PUBLISHABLE_KEY`; the secret key remains isolated.
- `config/apiError.js`, `config/validation.js`, and `middleware/errorMiddleware.js` add the standard error envelope/code and generic 500 handling while preserving existing compatibility.
- `contracts/openapi.json` covers the core v1 contract and bearer auth.
- Remaining: apply the schema, run pgTAP/RLS, and integration-test `/v1` against a real Supabase project before switching any client.

### Mobile schema upgrade

- `apps/mobile/lib/core/config/database_tables.dart` and `local_db_service.dart` now use local DB version 10.
- Upgrade adds local `garments` and `garment_photos` tables plus garment fields on orders; the v9 outbox is preserved unchanged.
- `clearAllData` includes the new tables. `flutter test` and `flutter analyze` pass (0 errors).

### Web companion reduction

- `App.jsx` now exposes only auth, public invoice, dashboard, customers, orders/new order/edit, payments, and profile. Ledger, deliveries, notifications, karigars, staff, inventory, and internal invoices are hidden routes. Their pages remain available for legacy use.

### API v1 additional endpoints (this pass)

- `controllers/v1/customersController.js` implements GET/POST `/v1/customers` and GET/PATCH/DELETE `/v1/customers/:id` with search, cursor pagination, soft delete, and optimistic `version` checks.
- `controllers/v1/calendarController.js` implements GET `/v1/today` (late/today/tomorrow in IST) and GET `/v1/calendar/load` (due-date range).
- `controllers/v1/garmentsController.js` adds POST `/v1/garments/:id/alteration` to send a garment back, reset status to pending, and increment `alteration_count`.
- `controllers/v1/photosController.js` adds POST `/v1/garments/:id/photos` to verify an uploaded object and attach a `garment_photos` row scoped to the caller's shop.
- `controllers/v1/shareLinksController.js` adds POST `/v1/orders/:id/share-link` and DELETE `/v1/orders/:id/share-link`; revocation keeps the link row as an audit record and sets `revoked_at`.
- `controllers/v1/publicInvoiceController.js` implements public GET `/v1/public/invoices/:token`: hashed token lookup, expiry/revocation -> 410, read-only invoice with no customer phone/address/measurements/photos/internal costs.
- `controllers/v1/accountController.js` implements GET `/v1/account/export` (all typed tables for the shop) and DELETE `/v1/account` (`confirm=DELETE`, Supabase admin user deletion).
- `controllers/uploadController.js` v1 upload now derives shop from `req.shopId`; file size/MIME/bucket remain validated.
- `routes/v1.js` mounts all new endpoints; `/v1/public/invoices/:token` is public before auth middleware; `/v1` remains beside `/api` during cutover.
- `contracts/openapi.json` covers customers, calendar, alteration, photo attach, share links, public invoice, account export/delete, and tags.
- `services/api/test`: `npm test` passes 176/176 after the additions.
- `node --check` passes for all new/changed backend files; `contracts/openapi.json` parses as JSON.
- Supabase migration SQL: `supabase/migrations/apply_v2_migration.sql` created for Supabase Dashboard SQL Editor (idempotent, safe to re-run).
- Mobile `auth_service.dart` migrated from `/api/auth/{register,verify,login}` to `/v1/me/{bootstrap,me}` for sign-up, email verification, and login. Supabase SDK remains the auth source of truth.
- Flutter `flutter test` and `flutter analyze` pass after auth migration.

Remaining: apply v2 migration via Supabase Dashboard, integration-test `/v1` against real Supabase, complete mobile simplified UI flow and sync `/v1`/cursor sync, full cutover verification, docs release readiness.

### Verification

- Backend: `npm test` -> 176 tests, 176 pass, 0 fail after auth/sync edits.
- Frontend: `npm run build` -> passes after route reduction.
- OpenAPI: `contracts/openapi.json` parses.
- Backend syntax: `node --check` clean for modified auth/sync/backfill files.
- Flutter: `flutter test` -> 45 tests pass.
- Flutter: `flutter analyze` -> 0 errors; remaining infos are pre-existing deprecations/style rules.
- No database migration has been applied and no production deployment was made.

## Remaining plan work

1. Apply the v2 migration (`supabase/migrations/apply_v2_migration.sql`) via Supabase Dashboard SQL Editor, then run pgTAP/RLS verification against the real project.
2. Run the Supabase-ID backfill dry run, review conflicts, then apply and deploy strict auth.
3. Integration-test `/v1` against a real Supabase project (bootstrap, garments/orders/payments, sync push/changes, photo URLs) and add contract tests.
4. Complete the mobile simplified UI flow and sync `/v1`/cursor sync; the v10 schema upgrade and outbox are in place. Auth endpoints already migrated to `/v1`; remaining mobile screens still use `/api` during cutover.
5. Run cutover rehearsal, full database+storage restore, and personal Android release readiness (signing backup, 2FA, restore rehearsal, monitoring).
6. Verify the app ID remains `com.example.stitchcraft` and Firebase/Android references match it; no Play Store release is planned.

## Manual blockers

- Supabase project live state (applied migrations, RLS, buckets, auth settings) is unknown; migration must be applied via Supabase Dashboard SQL Editor.
- Production data existence, authoritative money record, row/user counts, and hidden-feature usage are unknown; data migration remains out of scope.
- Firebase/Android configuration must reference `com.example.stitchcraft`.
- No Play Store release is planned; the app is Android-only for personal use and is distributed outside the store.
- Web frontend (`apps/web/src/services/api.js` and 47 component API calls) still uses `/api`; migration to `/v1` is pending after Supabase schema is applied.
