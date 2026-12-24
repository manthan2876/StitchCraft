# Troubleshooting & FAQ

## Troubleshooting

### Backend

**Server fails to start: `SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required`**
- Cause: `.env` missing or `SUPABASE_URL`/`SUPABASE_SERVICE_ROLE_KEY` not set.
- Fix: copy `.env.example` to `.env` and set both values. `SUPABASE_SERVICE_ROLE_KEY` must be a service-role/secret key (`sb_secret_...` or a JWT with `role === service_role`); anon keys are rejected.

**Server fails in production: `SUPABASE_URL must use https:// when NODE_ENV=production`**
- Cause: `SUPABASE_URL` uses `http://` while `NODE_ENV=production`.
- Fix: use an `https://` Supabase URL.

**Server fails in production: `CLIENT_URL (or ALLOWED_ORIGINS) is required when NODE_ENV=production`**
- Cause: CORS origin allowlist empty in production.
- Fix: set `CLIENT_URL` or `ALLOWED_ORIGINS` in `.env`/Render.

**`SUPABASE_SERVICE_ROLE_KEY must be a Supabase service-role/secret key`**
- Cause: key supplied is an anon/publishable key.
- Fix: use the service_role secret key from Supabase project settings → API. Never put it in client-side env.

**CORS `Not allowed by CORS` (403)**
- Cause: requesting origin not in the whitelist and not a localhost origin in non-production.
- Fix: add the origin to `ALLOWED_ORIGINS` (or `CLIENT_URL`). Mobile/curl requests with no `Origin` header are allowed.

**403 `Access denied. Not authorized for this shop.`**
- Cause: `X-Shop-Id` header references a shop the user doesn't own or belong to.
- Fix: send a valid `X-Shop-Id` for a shop where the user is owner or member (or omit header to use `user.shopId`).

**401 `User profile not found in application database`**
- Cause: Supabase auth user exists but no matching `users` record (by `supabaseId` or email).
- Fix: ensure the user registered through `/api/auth/register` (which provisions the profile).

**409 Conflict on order/inventory update**
- Cause: optimistic concurrency — `expectedVersion` mismatch; record was modified concurrently.
- Fix: reload the latest record and retry with the current `version`.

**`npm test` fails with import errors**
- Cause: tests are ESM (`"type": "module"`); run with `npm test` (Node ≥22), not `node --test` on individual files without module context.
- Fix: run `npm test` from `stitchcraft-backend`.

### Frontend

**Vite dev server won't start / env undefined**
- Cause: `.env` missing `VITE_API_URL`, `VITE_SUPABASE_URL`, or `VITE_SUPABASE_ANON_KEY`; Vite only exposes `VITE_*` (and `NEXT_PUBLIC_*`) vars.
- Fix: create `.env` from `.env.example`; restart the dev server after changing env.

**Public invoice shows expiration or stripped data**
- Cause: share token revoked/expired (30-day expiry → HTTP 410); response intentionally strips wholesale costs, margins, karigar assignments, internal notes.
- Fix: regenerate a share token via the order's share-token endpoint; this is expected behavior.

**Build fails**
- Cause: lint errors or missing env. Run `npm run lint` then `npm run build`.

### Mobile

**`flutter run` fails: environment validation error**
- Cause: `BACKEND_API_URL` uses `http://` in a release build, or `SUPABASE_URL` is not `https://`.
- Fix: use `https://` for release; HTTP is allowed only in debug (`isRelease: false`).

**Release build fails: `android/key.properties` missing**
- Cause: release signing keystore not configured.
- Fix: create `android/key.properties` with production keystore values; never commit it.

**Firebase/Workmanager not working**
- Cause: `google-services.json` / `GoogleService-Info.plist` missing or `firebase_options.dart` not populated.
- Fix: copy `lib/firebase_options.dart.example` → `lib/firebase_options.dart`, add platform files. Init failures are logged and do not prevent app launch.

**Build directory present but stale**
- `android/` and `linux/` Flutter configs exist; no `ios/` directory — iOS builds are not supported in this tree.

**Sync appears stuck**
- Check `SyncStatusScreen` for offline queues, last sync timestamps, and failed mutations. Background sync runs every 15 minutes only on connected networks; failed tasks return failure for platform retry. Remote pulls never auto-delete local records.

## FAQ

**Q: What is StitchCraft?**
A: A full-stack, multi-tenant tailor shop management platform for Indian masterji shops and boutiques — customers, measurements, orders, karigars, inventory, payments, khata/udhar ledger, deliveries, staff/roles — across a Node.js/Express backend, a React web dashboard, and a Flutter mobile app, with tri-lingual (EN/HI/GU) localization.

**Q: How do the parts connect?**
A: Web and mobile call the backend REST API (`/api`) over HTTPS and Supabase directly for auth/media. The backend connects to Supabase PostgreSQL with a service-role key (bypasses RLS). Mobile keeps an offline-first encrypted SQLite cache and syncs bi-directionally every 15 minutes via Workmanager.

**Q: What roles exist?**
A: `owner`, `manager`, `staff`, `karigar` (alias `tailor`). Owner has `*` (all permissions); manager/staff/karigar have bounded permission sets in `config/permissions.js`.

**Q: What is udhar / khata?**
A: `Khata` is the shop income/expense ledger. `Udhar` is pending customer balances — aggregated by `/api/customers/pending-balances` across unpaid/partial orders, with WhatsApp reminder links.

**Q: Is data multi-tenant?**
A: Yes. Every operational record is scoped by `shopId`; `protect` middleware enforces the active-shop boundary and rejects cross-shop access (403).

**Q: Can I use the public invoice without logging in?**
A: Yes. `GET /api/orders/public/:token` (and frontend `/invoice/share/:id`) is public, resolves by opaque share token with revocation and 30-day expiry, and strips internal costs/margins/staff assignments.

**Q: Does mobile work offline?**
A: Yes — writes go to encrypted local SQLite first and sync when connected. Remote pulls never delete local records.

**Q: Where are secrets stored?**
A: Locally in ignored files: `backend/.env`, `frontend/.env`, `mobile/env/dev.json`, `mobile/lib/firebase_options.dart`, platform Firebase files, `android/key.properties`. Never commit them.

**Q: Is there an OpenAPI spec?**
A: No. API behavior is documented in `docs/BACKEND.md` derived from route/controller source; no OpenAPI/Swagger or Postman collection exists in the repo.

**Q: What versions are current?**
A: Backend `1.1.0` (Node ≥22), Frontend `1.1.0`, Mobile `1.1.0+2` (Dart `^3.10.7`). Latest changelog entry: v1.1.0, 2026-12-10.

**Q: How do I report a security issue?**
A: Via GitHub Private Vulnerability Reporting or a private channel to the project owner — never in a public issue. See `SECURITY.md`.
