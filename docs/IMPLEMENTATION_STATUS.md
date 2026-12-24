# StitchCraft implementation status

Updated: 23 Dec 2026

## Implemented in this pass

### Phase 0 safety fixes

- `stitchcraft-backend/config/syncPolicy.js`
  - Removes tenant, ownership, audit, and auth fields from every sync payload, including nested objects and arrays.
  - Keeps the device-generated `id` and the client's `base_version` for conflict detection.
  - Requires the shop owner for shop-settings updates through sync; other roles receive a per-mutation `FORBIDDEN` rejection.
- `stitchcraft-backend/controllers/syncController.js`
  - Applies the sanitizer before every sync operation.
  - Rejects missing shop records instead of silently succeeding.
  - Shop updates now use only the sanitized fields.
- `stitchcraft-backend/test/phase8_sync_policy.test.js`
  - Covers nested protection, non-object payloads, and owner-only shop updates.
- `stitchcraft-backend/config/userResolver.js`
  - Resolves application profiles by Supabase user ID only.
  - Auto-creates an owner profile and shop by ID for first login; no email linking.
- `stitchcraft-backend/controllers/authController.js`
  - Login and registration no longer fall back to email. Registration looks up by Supabase ID.
- `stitchcraft-backend/middleware/authMiddleware.js`
  - Protected routes no longer link a missing profile by email.
- `stitchcraft-backend/scripts/backfill_supabase_ids.js`
  - Dry-run by default; `--apply` links existing profiles to Supabase users by email after review.
  - Run before deploying the strict auth change. It does not modify Supabase users.
- `stitchcraft-backend/controllers/uploadController.js`
  - Upload URL requests now require a valid bucket, MIME type, positive size, and active shop.
  - Added `validateUploadRequest` and tests for missing/invalid fields and the 10 MB limit.
- `stitchcraft-backend/test/phase4_authorization_security.test.js`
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

- `stitchcraft-mobile/lib/core/config/database_tables.dart` and `local_db_service.dart` now use local DB version 10.
- Upgrade adds local `garments` and `garment_photos` tables plus garment fields on orders; the v9 outbox is preserved unchanged.
- `clearAllData` includes the new tables. `flutter test` and `flutter analyze` pass (0 errors).

### Web companion reduction

- `App.jsx` now exposes only auth, public invoice, dashboard, customers, orders/new order/edit, payments, and profile. Ledger, deliveries, notifications, karigars, staff, inventory, and internal invoices are hidden routes. Their pages remain available for legacy use.

### Verification

- Backend: `npm test` -> 176 tests, 176 pass, 0 fail after auth/sync edits.
- Frontend: `npm run build` -> passes after route reduction.
- OpenAPI: `contracts/openapi.json` parses.
- Backend syntax: `node --check` clean for modified auth/sync/backfill files.
- Flutter: `flutter test` -> 45 tests pass.
- Flutter: `flutter analyze` -> 0 errors; remaining infos are pre-existing deprecations/style rules.
- No database migration has been applied and no production deployment was made.

## Remaining plan work

1. Apply the v2 migration to a copy/staging, run pgTAP/RLS and per-shop reconciliation, then roll it out only after the phase-0 audit.
2. Run the Supabase-ID backfill dry run, review conflicts, then apply and deploy strict auth.
3. Integration-test `/v1` against a real Supabase project (bootstrap, garments/orders/payments, sync push/changes, photo URLs) and add contract tests.
4. Complete the mobile simplified UI flow and sync `/v1`/cursor sync; the v10 schema upgrade and outbox are in place.
5. Run cutover rehearsal, full database+storage restore, Play closed test, and release readiness.
6. Apply the permanent app ID/Firebase/Play changes and communicate the app-identity break.

## Manual blockers

- Supabase project live state (applied migrations, RLS, buckets, auth settings) is unknown.
- Production data existence, authoritative money record, row/user counts, and hidden-feature usage are unknown.
- Firebase/Play configuration must be updated for `com.stitchcraft.app`.
- The app ID change is intentionally breaking; existing unsynced phone data must reach the server before the switch.
