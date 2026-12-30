# StitchCraft Production Operations Runbook

This runbook covers the operational pieces required for running StitchCraft reliably in production (Supabase PostgreSQL/Auth/Storage + Node/Express API + React/Vite Web + Flutter Mobile).

---

## 1. Deployment Topology & CI/CD

| Component | Path | Workflow | Key Endpoints / Notes |
|---|---|---|---|
| **API** | `services/api/` | `.github/workflows/api.yml` | Node >= 22, Express 5, `/v1/health` (liveness), `/v1/ready` (DB connectivity) |
| **Web** | `apps/web/` | `.github/workflows/web.yml` | Vite + React 19, SPA rewrites in `vercel.json`, local UPI QR (`qrcode`) |
| **Mobile** | `apps/mobile/` | `.github/workflows/mobile.yml` | Flutter, local SQLite (`sqflite_sqlcipher`) + `mutation_outbox` |
| **Account Purge** | `services/api/scripts/purge_deleted_accounts.js` | `.github/workflows/purge-accounts.yml` | Daily cron at `02:30 UTC` (`08:00 IST`) + manual `workflow_dispatch` |

### Required GitHub Secrets (for purge workflow)
- `SUPABASE_URL`
- `SUPABASE_SERVICE_ROLE_KEY`
- `PHOTO_UPLOAD_BUCKET` (default: `maap-images`)
- `PROFILE_UPLOAD_BUCKET` (default: `profile-images`)

### Play Store Release Gate
- Override the placeholder Android `applicationId` (`com.example.stitchcraft`) before release:
  ```bash
  flutter build appbundle --release -Pstitchcraft.applicationId=in.yourdomain.stitchcraft
  ```

---

## 2. Database Constraints, Indexes & State Machine

### Key Migrations Added for Release Readiness
- `supabase/migrations/20261230000000_release_readiness_phase0.sql`
  - `payments.idempotency_key` + unique index `(shop_id, idempotency_key)` where non-null
  - Idempotent `record_payment_atomic` RPC (row-locked, prevents overpayment & double-charges)
  - `orders.cancel_resolution` (`refund` / `forfeit` / `credit`) & `orders.cancel_note`
  - `shops.deletion_requested_at` & `shops.purge_after_at` (30-day grace period)
  - `expenses` (sync-enabled), `notifications`, and `device_tokens` tables with RLS
  - Indexes: `orders_shop_created_desc_idx`, `payments_shop_paid_at_desc_idx`, `customers_shop_name_lower_idx`
- `supabase/migrations/20261230010000_status_transitions_and_purge_rpc.sql`
  - `garments_validate_status_transition` trigger enforcing legal moves
  - `stitchcraft_v2.get_shops_ready_for_purge()` RPC (service role only)

### Garment Status Transition Rules
| From | Allowed To |
|---|---|
| `pending` | `stitching`, `ready`, `cancelled` |
| `stitching` | `pending`, `ready`, `delivered`, `cancelled` |
| `ready` | `stitching`, `delivered`, `cancelled` |
| `delivered` | `stitching` (alteration reopen only) |
| `cancelled` | *(terminal — no transitions allowed)* |

### Order Cancellation & Advance Policy
- If net paid amount (`paid_paise`) is `> 0`, `POST /v1/orders/:id/cancel` **requires** `cancelResolution`:
  - `refund`: records an idempotent refund payment via `record_payment_atomic` (`cancel-refund-<orderId>`).
  - `forfeit`: keeps the advance recorded in the ledger and annotates the order as forfeited.
  - `credit`: keeps the advance recorded in the ledger and marks it as customer credit.
- Payments from deleted/cancelled orders are **never hidden** in `GET /v1/payments`; they include `order_deleted`, `order_cancelled`, and `cancel_resolution`.

---

## 3. Backup & Recovery

- **Automated Backups:** Enable daily Supabase automated backups (and PITR on Pro plans if available).
- **Off-site Logical Backup (weekly):** Run `pg_dump` to encrypted cold storage covering the `stitchcraft_v2` schema.
- **Storage Buckets:** Enable versioning / periodic sync for `maap-images` and `profile-images`.
- **Quarterly Restore Drill:**
  1. Restore the latest DB snapshot into a staging Supabase project.
  2. Run `node services/api/scripts/reconcile_order_totals.js` to verify zero `total_paise` drift.
  3. Point a staging API build at the restored DB and verify `/v1/ready`, login, order listing, and payments.
  4. Record measured RTO (target: < 1 hour) and RPO (target: < 24 hours, or < 5 min with PITR).

---

## 4. Monitoring, Logging & Alerting

- **Endpoints:**
  - `GET /v1/health` — process liveness (uptime monitor every 1 min).
  - `GET /v1/ready` — DB reachability (returns `503` if Supabase is unreachable).
- **Recommended Sentry / Error Tracking:**
  - API: `@sentry/node` capturing unhandled exceptions, 5xx responses, and `/v1/sync/push` failures.
  - Web: `@sentry/react` capturing boundary errors and failed API calls.
  - Mobile: `sentry_flutter` capturing sync errors, `VERSION_CONFLICT` spikes, and SQLite exceptions.
- **Alert Thresholds:**
  - `/v1/ready` failing for 2 consecutive checks (page immediately).
  - API 5xx rate > 2% over 5 minutes.
  - Elevated `/v1/sync/push` rejections or conflicts.
  - Failure in `.github/workflows/purge-accounts.yml`.

---

## 5. Maintenance Scripts

All scripts live in `services/api/scripts/` and require `SUPABASE_URL` & `SUPABASE_SERVICE_ROLE_KEY`:

| Script | Purpose | Usage |
|---|---|---|
| `reconcile_order_totals.js` | Detect/repair drifted `orders.total_paise` | `node scripts/reconcile_order_totals.js [--apply]` |
| `purge_deleted_accounts.js` | Purge expired 30-day deleted shops & photos | `node scripts/purge_deleted_accounts.js [--apply]` |
| `recover_deleted_account.js` | Restore & unban an account within 30 days | `node scripts/recover_deleted_account.js <shop_or_owner_id>` |
