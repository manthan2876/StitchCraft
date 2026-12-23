# Security & Environment Considerations

## Security expectations (from SECURITY.md)

- Report vulnerabilities via GitHub Private Vulnerability Reporting, not public issues.
- Store secrets only in local ignored files or deployment secret managers; never commit `.env`, Firebase config files, signing keys, tokens, customer data, or build output.
- Validate and authorize every API request server-side, scoping queries to the authenticated user's active `shopId`.
- Enforce two-tier validation on all inputs (request middleware + table/schema validators).
- Use bounded, linear (non-backtracking) regular expressions; enforce length bounds before matching (email ≤254 chars).
- Rate-limit API/auth/upload/destructive/public-invoice endpoints.
- Keep dependencies updated; Dependabot and CodeQL run via GitHub Actions.
- Rely on managed Supabase Auth session lifecycles; do not store raw session credentials in unmanaged browser storage.
- Rotate credentials immediately if exposed.

## Backend security controls (implemented)

- **Helmet** security headers; `crossOriginResourcePolicy: cross-origin`.
- **CORS**: strict origin whitelist (`CLIENT_URL`, `ALLOWED_ORIGINS`, default Vercel origins); no-origin requests (mobile/curl) allowed; localhost only in non-production; 403 otherwise.
- **Rate limiting** (`express-rate-limit`): API 300/15m, auth 10/15m, upload 30/15m, destructive 10/15m, public invoice 60/15m; destructive limiter applied to all `DELETE` routes.
- **Two-tier validation**: `middleware/validationMiddleware.js` (request) + `utils/tableValidators.js` (model write).
- **Tenant isolation**: all operational collections filtered on `shopId: req.user.shopId`; `X-Shop-Id` validated against ownership/membership.
- **RBAC**: `owner` (`*`), `manager`, `staff`, `karigar`/`tailor` permission matrix; `authorize`, `requirePermission`, `requireAnyPermission` middleware.
- **Service-role isolation**: dedicated `supabase` client with `accessToken` override so user sessions never override the server `Authorization` header under RLS; stateless `supabaseAuthAdmin`; per-request non-persisting `createAuthClient`.
- **ReDoS protection**: bounded `$regex` (pattern ≤200 chars, validated flags), deterministic patterns.
- **Public invoices**: opaque `shareToken`/`shareTokenHash`, revocation + 30-day expiry (HTTP 410), strips wholesale costs/profit margins/karigar assignments/internal notes.
- **Storage**: private buckets `profile-images`, `maap-images` (10 MB, MIME-restricted); signed URLs via `/api/upload`.
- **Graceful shutdown**: `SIGTERM`/`SIGINT` with 10s force-exit fallback.
- **Firebase Admin** (optional FCM): gracefully handles unconfigured credentials.

## Firebase credentials (mobile)

Must remain local and ignored by Git:
- `stitchcraft-mobile/lib/firebase_options.dart`
- `stitchcraft-mobile/android/app/google-services.json`
- `stitchcraft-mobile/ios/Runner/GoogleService-Info.plist` (if created)

If a Firebase key is exposed, rotate/revoke it in Google/Firebase — removing the file alone does not invalidate an already-exposed key. Historical secret alerts require external rotation/revocation; code changes alone cannot resolve them.

## Environment variable reference

### Backend (`.env`)

| Variable | Required | Default | Notes |
|---|---|---|---|
| `NODE_ENV` | no | `development` | `production` enables stricter validation |
| `PORT` | no | `5000` | 1–65535 |
| `SUPABASE_URL` | yes | — | absolute URL; `https://` required in production |
| `SUPABASE_SERVICE_ROLE_KEY` | yes | — | service-role/secret key only |
| `UPLOAD_BUCKETS` | no | `profile-images,maap-images` | ≥1 bucket |
| `CLIENT_URL` | yes\* | — | CORS origin; required in production if `ALLOWED_ORIGINS` unset |
| `ALLOWED_ORIGINS` | no | — | comma-separated extra origins |
| `FIREBASE_SERVICE_ACCOUNT` | no | — | JSON service account for FCM |

\* required in production when `ALLOWED_ORIGINS` is not set.

### Frontend (`.env`)

| Variable | Required | Notes |
|---|---|---|
| `VITE_API_URL` | yes | backend base URL, e.g. `http://localhost:5000/api` |
| `VITE_SUPABASE_URL` | yes | Supabase project URL |
| `VITE_SUPABASE_ANON_KEY` | yes | Supabase publishable/anon key |

Never prefix `SUPABASE_SERVICE_ROLE_KEY`/`SUPABASE_JWT_SECRET` with `VITE_`/`NEXT_PUBLIC_`.

### Mobile (`env/dev.json`, injected via `--dart-define-from-file`)

| Key | Notes |
|---|---|
| `BACKEND_API_URL` | HTTP allowed only in debug; release requires `https://` |
| `SUPABASE_URL` | must be `https://` |
| `SUPABASE_ANON_KEY` | Supabase anon/publishable key |
| `WEB_INVOICE_URL` | public invoice web origin |

## Runtime requirements

- Backend: Node.js ≥22 (ESM), npm; Supabase project with PostgreSQL/Auth/Storage.
- Frontend: Node.js ≥22, npm; Supabase client keys.
- Mobile: Flutter SDK compatible with Dart `^3.10.7`; Android SDK (API 21+); Supabase project; Firebase optional for FCM. No `ios/` directory — iOS not configured.

## .gitignore

Each module has a `.gitignore`. Ignored/build artifacts are not committed. Root `.gitignore` applies to repo root. Verify secrets are ignored before committing.
