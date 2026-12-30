/**
 * Live StitchCraft v3 API/DB integration tests.
 * Runs against a running v3 API instance when TEST_API_BASE_URL is configured;
 * skips cleanly when not configured so CI without secrets stays green.
 *
 * Usage:
 *   TEST_API_BASE_URL=https://staging-api.example.com/v1 npm run test:live
 *   (Optional) TEST_AUTH_TOKEN=<bearer-jwt> for authenticated vertical slice checks
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';

const baseUrl = (process.env.TEST_API_BASE_URL || '').replace(/\/+$/, '');
const authToken = process.env.TEST_AUTH_TOKEN || '';

const authed = (method, path, body) => fetch(`${baseUrl}${path}`, {
  method,
  headers: {
    'Content-Type': 'application/json',
    Authorization: `Bearer ${authToken}`,
  },
  body: body === undefined ? undefined : JSON.stringify(body),
});

test('GET /health returns 200 ok for stitchcraft_v3', { skip: !baseUrl }, async () => {
  const res = await fetch(`${baseUrl}/health`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.status, 'ok');
  assert.equal(body.schema, 'stitchcraft_v3');
});

test('GET /ready verifies database reachability', { skip: !baseUrl }, async () => {
  const res = await fetch(`${baseUrl}/ready`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.db, 'ok');
  assert.equal(body.schema, 'stitchcraft_v3');
});

test('GET /payments requires auth', { skip: !baseUrl }, async () => {
  const res = await fetch(`${baseUrl}/payments`);
  assert.equal(res.status, 401);
});

test('GET /dashboard/summary returns v3 KPIs (no expenses)', { skip: !baseUrl || !authToken }, async () => {
  const res = await authed('GET', '/dashboard/summary');
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(typeof body.data?.activeOrdersCount, 'number');
  assert.equal(typeof body.data?.netCollectedPaise, 'number');
  assert.equal(body.data?.totalExpensesPaise, undefined);
});

test('Atomic v3 vertical slice: customer -> order -> payment -> alteration retry', { skip: !baseUrl || !authToken }, async () => {
  const customerId = randomUUID();
  const orderId = randomUUID();
  const paymentId = randomUUID();
  const mutAlter = randomUUID();
  const dueDate = new Date(Date.now() + 3 * 86400000).toISOString().slice(0, 10);

  // 1. Push customer + order + payment out-of-order; server sorts parent-first atomically.
  const pushRes = await authed('POST', '/sync/push', {
    mutations: [
      {
        mutationId: randomUUID(),
        entity: 'payments',
        op: 'create',
        entityId: paymentId,
        payload: { order_id: orderId, kind: 'payment', amount_paise: 50000, method: 'upi' },
      },
      {
        mutationId: randomUUID(),
        entity: 'orders',
        op: 'create',
        entityId: orderId,
        payload: {
          customer_id: customerId,
          notes: 'v3 live smoke',
          garments: [{ type_name: 'Blouse', due_date: dueDate, price_paise: 100000, lining_paise: 0 }],
        },
      },
      {
        mutationId: randomUUID(),
        entity: 'customers',
        op: 'create',
        entityId: customerId,
        payload: { name: 'V3 Smoke Test', phone: '9000000000' },
      },
    ],
  });
  assert.equal(pushRes.status, 200);
  const pushBody = await pushRes.json();
  for (const r of pushBody.data?.results || []) {
    assert.equal(r.status, 'applied', `expected applied, got ${JSON.stringify(r)}`);
  }

  // 2. Fetch created garment and verify atomic alteration_delta retry never double-counts.
  const orderRes = await authed('GET', `/orders/${orderId}`);
  assert.equal(orderRes.status, 200);
  const orderData = (await orderRes.json()).data;
  const garmentId = orderData.garments[0].id;
  assert.equal(orderData.balancePaise, 50000);

  const alterOnce = await authed('POST', `/garments/${garmentId}/alteration`, {
    alterationDelta: 1,
    mutationId: mutAlter,
  });
  assert.equal(alterOnce.status, 200);
  const countAfterFirst = (await alterOnce.json()).data.garment.alteration_count;

  const alterRetry = await authed('POST', `/garments/${garmentId}/alteration`, {
    alterationDelta: 1,
    mutationId: mutAlter,
  });
  assert.equal(alterRetry.status, 200);
  const countAfterRetry = (await alterRetry.json()).data.garment.alteration_count;
  assert.equal(countAfterRetry, countAfterFirst, 'retried alteration_delta must not double-count');

  // 3. Soft-delete smoke customer (keeps DB clean).
  const delCust = await authed('DELETE', `/customers/${customerId}`);
  assert.equal(delCust.status, 200);
});
