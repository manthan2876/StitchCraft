import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const apiRoot = path.resolve(__dirname, '..');

test('sync.js delegates all writes atomically to apply_sync_mutation and sorts parent-first', () => {
  const src = fs.readFileSync(path.join(apiRoot, 'src/controllers/v1/sync.js'), 'utf8');
  assert.ok(src.includes("rpc('apply_sync_mutation'"), 'must use atomic apply_sync_mutation RPC');
  assert.ok(src.includes('sortMutationsParentFirst'), 'must sort mutations parent-first');
  assert.ok(src.includes("data?.status === 'stale'"), 'must surface stale edits with serverRow');
  assert.equal(src.includes('garment_photos'), false, 'must not reference removed garment_photos');
  assert.equal(src.includes('garment_catalog'), false, 'must not reference removed garment_catalog');
  assert.equal(src.includes('expenses'), false, 'must not reference removed expenses');
});

test('paymentsController.js uses v3 add_payment RPC with payment/refund only', () => {
  const src = fs.readFileSync(path.join(apiRoot, 'src/controllers/v1/paymentsController.js'), 'utf8');
  assert.ok(src.includes("rpc('add_payment'"), 'must call v3 add_payment RPC');
  assert.ok(src.includes('order_balances'), 'must read balance from order_balances view');
  assert.ok(src.includes('formatOrderNo'), 'must format order_no as ORD-0001');
  assert.equal(src.includes('record_payment_atomic'), false, 'must not call v2 RPC');
});

test('shareLinksController.js writes share_token_hash directly on orders', () => {
  const src = fs.readFileSync(path.join(apiRoot, 'src/controllers/v1/shareLinksController.js'), 'utf8');
  assert.ok(src.includes('share_token_hash'), 'must store share_token_hash on orders');
  assert.ok(src.includes('share_expires_at'), 'must store share_expires_at on orders');
  assert.equal(src.includes("'share_links'"), false, 'must not reference removed share_links table');
});

test('v1.js mounts only v3 routes and removes legacy v2 routes', () => {
  const src = fs.readFileSync(path.join(apiRoot, 'src/routes/v1.js'), 'utf8');
  const required = [
    '/health',
    '/ready',
    '/me/bootstrap',
    '/me',
    '/me/cancel-deletion',
    '/dashboard/summary',
    '/garment-types',
    '/households',
    '/customers',
    '/measurements',
    '/orders',
    '/garments',
    '/garments/:id/alteration',
    '/payments',
    '/balances',
    '/sync/push',
    '/sync/changes',
    '/account/export',
    '/account',
  ];
  for (const route of required) {
    assert.ok(src.includes(`'${route}'`), `route ${route} must be mounted in v1.js`);
  }

  const removed = [
    '/shops',
    '/notifications',
    '/ledger/expenses',
    '/account/import',
    '/garments/:id/conflict',
    '/garments/:id/photos',
    '/photos/:id',
  ];
  for (const route of removed) {
    assert.equal(src.includes(`'${route}'`), false, `legacy route ${route} must be removed from v1.js`);
  }
});

test('v3 atomic sync migration and isolation SQL test exist', () => {
  assert.ok(
    fs.existsSync(path.resolve(apiRoot, '../../supabase/migrations/20261231010000_stitchcraft_v3_schema.sql')),
  );
  const syncMig = fs.readFileSync(
    path.resolve(apiRoot, '../../supabase/migrations/20261231030000_stitchcraft_v3_sync_rpc.sql'),
    'utf8',
  );
  assert.ok(syncMig.includes('create or replace function apply_sync_mutation'));
  assert.ok(syncMig.includes('merge_jsonb_object'));
  assert.ok(
    fs.existsSync(path.resolve(apiRoot, '../../supabase/tests/v3_isolation_and_sync.sql')),
  );
  assert.equal(
    fs.existsSync(path.join(apiRoot, 'scripts/reconcile_order_totals.js')),
    false,
    'obsolete reconcile_order_totals.js must be removed',
  );
});
