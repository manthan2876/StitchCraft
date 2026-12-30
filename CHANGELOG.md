# Changelog

All notable changes to **StitchCraft** are documented in this file.

## Unreleased

### Changed
- Added the `stitchcraft_v3` clean PostgreSQL schema and sync RPC.
- Moved the maintained API surface to `/v1`.
- Reduced the web app to families, customers, garment catalog, orders, payments, profile, dashboard, and public invoices.
- Reduced the mobile domain model and SQLite mirror to households, customers, garment types, measurements, orders, garments, payments, and sync state.
- Removed the legacy implementation-plan and duplicate implementation documentation in favor of the maintained docs set.

### Migration
- The v3 schema migrations and destructive old-schema drop migration require explicit staging review and backup before production use.
- Supabase Storage and RLS behavior must be verified against the live project after migration.

## [1.1.0] - 2026-12-10

### Added
- **Health & Keep-Alive Routing:** Added unauthenticated `GET` / `HEAD /api/health` endpoint with a lightweight Supabase `app_records` connectivity ping and updated `render.yaml` `healthCheckPath`.
- **Supabase Production Hardening:** Added migration `20261209120000_reenable_rls_and_app_records_indexes.sql` to re-enable Row Level Security across `public.app_records` and all 17 domain tables, add runtime JSONB expression indexes, align user role constraints, and bound private storage buckets (`10 MB`, allowed MIME types).
- **Vercel–Supabase Integration Support:** Configured Vite `envPrefix: ['VITE_', 'NEXT_PUBLIC_']` and frontend Supabase client fallbacks so Vercel integration public vars work cleanly while keeping server secrets (`SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_JWT_SECRET`, `POSTGRES_*`) excluded from the client bundle.
- **Startup Validation & Graceful Shutdown:** Added `config/env.js` fail-fast validation, bounded JSON payload limits, production error masking, CORS HTTP `403` status handling, and `SIGTERM`/`SIGINT` graceful shutdown.

### Security
- **Service-Role DB Isolation:** Separated the DB/Storage `supabase` client from per-request `createAuthClient()` and `supabaseAuthAdmin` so end-user auth sessions never overwrite the server `service_role` authorization header under RLS.
- **Route-Level RBAC:** Enforced `requirePermission` / `requireAnyPermission` across `ledger`, `inventory`, `customers`, `shops`, and `orders` routes in alignment with `config/permissions.js`.
- **Optimistic Concurrency & Input Hardening:** Added `expectedVersion` conditional updates (`409 Conflict` on race) for inventory stock movements and payment/order financial summaries; escaped/bounded regex searches in karigar and machine controllers; validated `https://` `screenshotUrl` and bounded `utr`/`notes` on public payment proofs; enforced `10 MB` + MIME metadata on web/mobile uploads.
- **Dependency & CodeQL Remediation:** Resolved all open CodeQL alerts (`#83–#85`) and Dependabot alerts (`glob`, `minimatch`, `fast-xml-parser`, `websocket-driver`, `cross-spawn`) with `0` remaining vulnerabilities in `npm audit`.

### Mobile & CI
- Enabled Android R8 minification/resource shrinking with `proguard-rules.pro` and explicit `android:usesCleartextTraffic="false"`.
- Updated CI mobile analysis step (`flutter analyze --no-fatal-infos`) for Flutter 3.50 `material.dart` deprecation info notices while keeping warnings and errors fatal.
- Aligned `.env.example`, `env/env.example.json` (`WEB_INVOICE_URL`), and module READMEs.
