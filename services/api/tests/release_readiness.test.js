import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const apiRoot = path.resolve(__dirname, '..');

test('sync.js strips total_paise from ALLOWED_FIELDS.orders and routes payments through record_payment_atomic', () => {
  const src = fs.readFileSync(path.join(apiRoot, 'src/controllers/v1/sync.js'), 'utf8');
  const ordersLine = src.match(/orders:\s*\[[^\]]+\]/);
  assert.ok(ordersLine, 'orders allowlist should exist');
  assert.equal(ordersLine[0].includes('total_paise'), false, 'total_paise must not be client-writable via sync');
  assert.ok(src.includes("entity === 'orders' ? { total_paise: 0 }"), 'orders create must initialize total_paise to 0 on server');
  assert.ok(src.includes("rpc('record_payment_atomic'"), 'synced payments must use record_payment_atomic');
  assert.ok(src.includes('ROW_NO_LONGER_EXISTS'), 'duplicate mutation must check if target row still exists');
  assert.ok(src.includes('RECORD_ALREADY_EXISTS'), 'create PK conflict must return conflict instead of silently dropping');
  assert.equal(src.includes('VERSION_CONFLICT'), false, 'updates and deletes must use last-write-wins without version conflicts');
});

test('paymentsController.js supports Idempotency-Key and keeps deleted-order payments visible', () => {
  const src = fs.readFileSync(path.join(apiRoot, 'src/controllers/v1/paymentsController.js'), 'utf8');
  assert.ok(src.includes('p_idempotency_key'), 'direct payments must pass idempotency key to RPC');
  assert.ok(src.includes("req.get('Idempotency-Key')"), 'must read Idempotency-Key header');
  assert.equal(src.includes('activeOrderIds.has(p.order_id)'), false, 'must not hide cash from deleted orders');
  assert.ok(src.includes('order_deleted'), 'payments should annotate order_deleted state');
});

test('shareLinksController.js revokes all active share links for an order', () => {
  const src = fs.readFileSync(path.join(apiRoot, 'src/controllers/v1/shareLinksController.js'), 'utf8');
  const fnMatch = src.match(/export const revokeOrderShareLink[\s\S]+$/);
  assert.ok(fnMatch, 'revokeOrderShareLink should exist');
  assert.equal(fnMatch[0].includes('.limit(1)'), false, 'must not limit revoke to only 1 link');
  assert.ok(fnMatch[0].includes('revokedCount'), 'should return revokedCount');
});

test('photosController.js soft-deletes photos before storage cleanup', () => {
  const src = fs.readFileSync(path.join(apiRoot, 'src/controllers/v1/photosController.js'), 'utf8');
  const deleteFn = src.match(/export const deletePhoto[\s\S]+$/);
  assert.ok(deleteFn, 'deletePhoto should exist');
  assert.equal(deleteFn[0].includes('.delete()'), false, 'must not hard-delete garment_photos rows');
  assert.ok(deleteFn[0].includes('deleted_at'), 'must soft-delete via deleted_at');
});

test('v1.js mounts all required missing routes and /ready endpoint', () => {
  const src = fs.readFileSync(path.join(apiRoot, 'src/routes/v1.js'), 'utf8');
  const expected = [
    '/ready',
    '/auth/update-password',
    '/auth/resend-verification',
    '/shops',
    '/shops/:id',
    '/notifications',
    '/notifications/mark-read',
    '/notifications/:id/read',
    '/notifications/device-tokens',
    '/ledger/expenses',
    '/ledger/expenses/:id',
    '/account/import',
  ];
  for (const route of expected) {
    assert.ok(src.includes(`'${route}'`), `route ${route} must be mounted in v1.js`);
  }
});

test('Phase 0 status transition trigger and maintenance scripts are present', () => {
  const migrationPath = path.resolve(
    apiRoot,
    '../../supabase/migrations/20261230010000_status_transitions_and_purge_rpc.sql',
  );
  const mig = fs.readFileSync(migrationPath, 'utf8');
  assert.ok(mig.includes('INVALID_STATUS_TRANSITION'), 'status transition trigger must reject illegal moves');
  assert.ok(mig.includes('get_shops_ready_for_purge'), 'purge RPC must exist');

  for (const script of [
    'scripts/reconcile_order_totals.js',
    'scripts/purge_deleted_accounts.js',
    'scripts/recover_deleted_account.js',
    'integration/live.js',
  ]) {
    assert.ok(fs.existsSync(path.join(apiRoot, script)), `${script} must exist`);
  }
});

test('dashboard summary route and structured JSON requestLogger are wired', () => {
  const routes = fs.readFileSync(path.join(apiRoot, 'src/routes/v1.js'), 'utf8');
  assert.ok(routes.includes("'/dashboard/summary'"), '/dashboard/summary must be mounted');
  assert.ok(routes.includes('requestLogger'), 'requestLogger middleware must be mounted');
  assert.ok(fs.existsSync(path.join(apiRoot, 'src/controllers/v1/dashboardController.js')));
  assert.ok(fs.existsSync(path.join(apiRoot, 'src/middleware/requestLogger.js')));
});
