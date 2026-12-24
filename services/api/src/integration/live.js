import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import dotenv from 'dotenv';

dotenv.config({ path: path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../.env.test') });

const baseUrl = process.env.API_URL || 'http://127.0.0.1:5000/api';
const parsedBaseUrl = new URL(baseUrl);
if (!['localhost', '127.0.0.1', '::1'].includes(parsedBaseUrl.hostname)) {
  throw new Error('Live integration tests are restricted to a local API_URL.');
}

const request = async (endpoint, options = {}) => {
  const response = await fetch(new URL(endpoint.replace(/^\//, ''), `${baseUrl.replace(/\/+$/, '')}/`), options);
  let body = null;
  try {
    body = await response.json();
  } catch {
    body = null;
  }
  return { status: response.status, headers: response.headers, body };
};

const login = async (email, password) => request('/auth/login', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ email, password }),
});

test('LIVE: status and public unknown token are handled safely', async () => {
  const status = await request('/status');
  assert.equal(status.status, 200);
  assert.ok(status.body && typeof status.body === 'object');

  const publicUnknown = await request('/orders/public/not-a-valid-share-token');
  assert.ok([400, 404].includes(publicUnknown.status), 'unknown public token should be rejected');
});

test('LIVE: owner login and authenticated module reads return successful payloads', async (t) => {
  const { TEST_EMAIL: email, TEST_PASSWORD: password } = process.env;
  if (!email || !password) {
    t.skip('TEST_EMAIL and TEST_PASSWORD are not available');
    return;
  }

  const auth = await login(email, password);
  assert.equal(auth.status, 200, 'test account login should succeed');
  assert.ok(auth.body?.token, 'login response should include an access token');
  const headers = { Authorization: `Bearer ${auth.body.token}` };

  const paths = [
    '/auth/profile',
    '/shops',
    '/dashboard/stats',
    '/customers',
    '/customers/pending-balances',
    '/orders',
    '/deliveries',
    '/inventory',
    '/ledger/summary',
    '/ledger/journal',
    '/ledger/transactions',
    '/ledger/expenses',
    '/notifications',
    '/karigars',
    '/staff',
    '/repairs',
    '/reports/month-end',
  ];

  for (const endpoint of paths) {
    const result = await request(endpoint, { headers });
    assert.equal(result.status, 200, `${endpoint} should return HTTP 200`);
    assert.ok(result.body !== null, `${endpoint} should return a JSON payload`);
    assert.ok(Array.isArray(result.body) || typeof result.body === 'object', `${endpoint} payload should be an object or array`);
  }

  const report = await request('/reports/month-end', { headers });
  assert.equal(report.status, 200);
  assert.ok(report.body.period?.start);
  assert.ok(report.body.period?.end);
  assert.ok(report.body.financial);
  assert.ok(report.body.production);
});

test('LIVE: missing and invalid tokens are rejected', async () => {
  const missing = await request('/dashboard/stats');
  assert.equal(missing.status, 401);

  const invalid = await request('/dashboard/stats', {
    headers: { Authorization: 'Bearer invalid-token' },
  });
  assert.equal(invalid.status, 401);
});

test('LIVE: customer validation runs after authentication and foreign CORS is not allowed', async (t) => {
  const { TEST_EMAIL: email, TEST_PASSWORD: password } = process.env;
  if (!email || !password) {
    t.skip('TEST_EMAIL and TEST_PASSWORD are not available');
    return;
  }
  const auth = await login(email, password);
  assert.equal(auth.status, 200);

  const validation = await request('/customers', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${auth.body.token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ name: 'QA-Validation-Only' }),
  });
  assert.equal(validation.status, 400);

  const cors = await request('/status', {
    headers: { Origin: 'https://qa-invalid-origin.example' },
  });
  assert.equal(cors.headers.get('access-control-allow-origin'), null);
});

test('LIVE: second shop cannot read, update, or delete a QA customer from the first shop', async (t) => {
  const { TEST_EMAIL: emailA, TEST_PASSWORD: passwordA, TEST_EMAIL_2: emailB, TEST_PASSWORD_2: passwordB } = process.env;
  if (!emailA || !passwordA || !emailB || !passwordB) {
    t.skip('Both dedicated test account credential pairs are required');
    return;
  }

  const [authA, authB] = await Promise.all([
    login(emailA, passwordA),
    login(emailB, passwordB),
  ]);
  assert.equal(authA.status, 200);
  assert.equal(authB.status, 200);
  const headersA = { Authorization: `Bearer ${authA.body.token}` };
  const headersB = { Authorization: `Bearer ${authB.body.token}` };
  const qaSuffix = `${Date.now()}-${Math.floor(Math.random() * 1_000_000)}`;
  const phone = `9${String(Date.now()).slice(-9)}`;
  let customerId;

  try {
    const created = await request('/customers', {
      method: 'POST',
      headers: {
        ...headersA,
        'Content-Type': 'application/json',
        'Idempotency-Key': `qa-cross-shop-${qaSuffix}`,
      },
      body: JSON.stringify({
        name: `QA-Cross-Shop-${qaSuffix}`,
        phone,
      }),
    });
    assert.equal(created.status, 201);
    customerId = created.body?._id || created.body?.id;
    assert.ok(customerId, 'created QA customer should have an identifier');

    const crossShopHeaders = {
      ...headersB,
      'x-shop-id': String(authA.body.shopId),
    };
    const read = await request(`/customers/${encodeURIComponent(customerId)}`, { headers: headersB });
    assert.ok([403, 404].includes(read.status), 'other shop should not read the QA customer');

    const update = await request(`/customers/${encodeURIComponent(customerId)}`, {
      method: 'PUT',
      headers: { ...crossShopHeaders, 'Content-Type': 'application/json' },
      body: JSON.stringify({ name: `QA-Unauthorized-Update-${qaSuffix}`, phone }),
    });
    assert.ok([403, 404].includes(update.status), 'other shop should not update the QA customer');

    const shopOverride = await request('/customers', { headers: crossShopHeaders });
    assert.equal(shopOverride.status, 403, 'other shop should not select the first shop via x-shop-id');

    const deletion = await request(`/customers/${encodeURIComponent(customerId)}`, {
      method: 'DELETE',
      headers: headersB,
    });
    assert.ok([403, 404].includes(deletion.status), 'other shop should not delete the QA customer');
  } finally {
    if (customerId) {
      const cleanup = await request(`/customers/${encodeURIComponent(customerId)}`, {
        method: 'DELETE',
        headers: headersA,
      });
      assert.equal(cleanup.status, 200, 'QA customer should be archived during cleanup');
      assert.match(cleanup.body?.message || '', /Customer archived successfully/i);
    }
  }
});
