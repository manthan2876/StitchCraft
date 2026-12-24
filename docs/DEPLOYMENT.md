# Deployment Guide

StitchCraft deploys three parts independently: backend on Render, frontend on Vercel, mobile to Android (Google Play) / local builds. iOS build is not configured in the repository (no `ios/` directory).

## Backend — Render

Render spec: `render.yaml` (root).

```yaml
services:
  - type: web
    name: stitchcraft-backend
    runtime: node
    rootDir: stitchcraft-backend
    buildFilter:
      paths:
        - stitchcraft-backend/**
    buildCommand: npm ci
    startCommand: node server.js
    healthCheckPath: /api/health
    envVars:
      - key: NODE_ENV        value: production
      - key: NODE_VERSION    value: "22"
      - key: PORT            value: 5000
      - key: SUPABASE_URL    sync: false
      - key: SUPABASE_SERVICE_ROLE_KEY sync: false
      - key: CLIENT_URL      sync: false
      - key: ALLOWED_ORIGINS sync: false
      - key: UPLOAD_BUCKETS  value: profile-images,maap-images
      - key: FIREBASE_SERVICE_ACCOUNT sync: false
```

Set in Render dashboard (or via `sync: false` secret vars):
- `SUPABASE_URL` — must be `https://` in production (fail-fast validation)
- `SUPABASE_SERVICE_ROLE_KEY` — service-role/secret key only (anon keys rejected)
- `CLIENT_URL` or `ALLOWED_ORIGINS` — required in production (CORS origin whitelist); defaults include `https://stitchcraft-swart.vercel.app`, `https://stitchcraft-frontend.vercel.app`, `https://stitchcraft-manthan152876.vercel.app`
- `UPLOAD_BUCKETS` — `profile-images,maap-images`
- `FIREBASE_SERVICE_ACCOUNT` — optional JSON for FCM push

Health check: `GET /api/health` (lightweight `app_records` ping; returns `{status:'ok'}` or 503 `{status:'degraded'}`). `render.yaml` `healthCheckPath: /api/health`.

Graceful shutdown: `SIGTERM`/`SIGINT` close the server with a 10s force-exit fallback.

Local equivalent: `cd stitchcraft-backend && npm ci && cp .env.example .env && npm start` (port 5000).

## Frontend — Vercel

Vercel spec: `vercel.json` (root).

```json
{
  "buildCommand": "cd stitchcraft-frontend && npm ci && npm run build",
  "outputDirectory": "stitchcraft-frontend/dist",
  "installCommand": "echo skip-root-install",
  "ignoreCommand": "if [ -z \"$VERCEL_GIT_PREVIOUS_SHA\" ] || [ -z \"$VERCEL_GIT_COMMIT_SHA\" ]; then exit 1; fi; git diff --quiet \"$VERCEL_GIT_PREVIOUS_SHA\" \"$VERCEL_GIT_COMMIT_SHA\" -- stitchcraft-frontend/",
  "framework": null,
  "rewrites": [{ "source": "/(.*)", "destination": "/index.html" }]
}
```

The build only runs when `stitchcraft-frontend/` changes (`ignoreCommand`).

### Option A — Vercel + Supabase Marketplace integration (recommended)

Vercel injects:
- Client-safe public vars: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY` (or `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_*`)
- Server-only vars (excluded from Vite client build): `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_JWT_SECRET`, `POSTGRES_*`

Vite `envPrefix: ['VITE_', 'NEXT_PUBLIC_']` picks up `NEXT_PUBLIC_SUPABASE_*`. Configure only:
```
VITE_API_URL=https://stitchcraft-backend.onrender.com/api
```

### Option B — Manual environment variables

Set in Vercel Project Settings:
```
VITE_API_URL=https://stitchcraft-backend.onrender.com/api
VITE_SUPABASE_URL=https://your-project.supabase.co
VITE_SUPABASE_ANON_KEY=your_supabase_publishable_or_anon_key
```

Never prefix `SUPABASE_SERVICE_ROLE_KEY` or `SUPABASE_JWT_SECRET` with `VITE_`/`NEXT_PUBLIC_`.

Local equivalent: `cd stitchcraft-frontend && npm ci && cp .env.example .env && npm run dev` (port 5173).

## Mobile — Android

Release:
```bash
cd stitchcraft-mobile
flutter build apk --release --dart-define-from-file=env/prod.json --obfuscate --split-debug-info=build/symbols
flutter build appbundle --release --dart-define-form-file=env/prod.json --obfuscate --split-debug-info=build/symbols
```

Requirements before release:
1. `android/key.properties` with production keystore values (release build fails otherwise — prevents debug-signed releases)
2. `BACKEND_API_URL` uses `https://` (enforced in release by `AppEnv.validate`)
3. Production Firebase files when FCM is enabled (`android/app/google-services.json`)
4. Run `flutter analyze`, `flutter test`, then the release build

R8 minification/resource shrinking enabled via `proguard-rules.pro`; `android:usesCleartextTraffic="false"`. App version `1.1.0+2` (`pubspec.yaml`).

No `ios/` directory in the repository; iOS build/deployment is not configured or verified.

## Database migrations

Supabase migrations live in `supabase/migrations/`. Apply via the Supabase CLI or dashboard SQL editor in filename order:
1. `20261030143000_app_records.sql`
2. `20261030150000_stitchcraft_schema.sql`
3. `20261030173000_table_validations.sql`
4. `20261105000000_harden_public_invoice_tokens.sql`
5. `20261106180000_phase6_relational_scalability.sql`
6. `20261123101500_disable_app_records_rls.sql`
7. `20261209120000_reenable_rls_and_app_records_indexes.sql`

Relational migration script (optional): `cd stitchcraft-backend && npm run migrate:relational` (`node scripts/migrate_to_relational.js`).

## Seed data

`cd stitchcraft-backend && npm run seed` — seeds demo shop, karigars, orders. Intended for local/dev demo data.

## Version pins

- Backend `1.1.0`, Node ≥22 (`engines`)
- Frontend `1.1.0`
- Mobile `1.1.0+2`, Dart SDK `^3.10.7`

## Unverified

- Production Rollbar/Sentry error tracking: not observed in code.
- CDN / edge caching: not configured.
- Blue-green or canary deployment: not configured.
- Mobile code signing identities/provisioning profiles beyond `android/key.properties`: not present.
