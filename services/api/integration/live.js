/**
 * Live API/DB integration smoke tests.
 * Runs against a staging API instance when TEST_API_BASE_URL is configured;
 * skips cleanly when not configured so CI without secrets stays green.
 *
 * Usage:
 *   TEST_API_BASE_URL=https://staging-api.example.com/v1 npm run test:live
 *   (Optional) TEST_AUTH_TOKEN=<bearer-jwt> for authenticated checks
 */
import test from 'node:test';
import assert from 'node:assert/strict';

const baseUrl = (process.env.TEST_API_BASE_URL || '').replace(/\/+$/, '');
const authToken = process.env.TEST_AUTH_TOKEN || '';

test('GET /health returns 200 ok', { skip: !baseUrl }, async () => {
  const res = await fetch(`${baseUrl}/health`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.status, 'ok');
});

test('GET /ready verifies database reachability', { skip: !baseUrl }, async () => {
  const res = await fetch(`${baseUrl}/ready`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.db, 'ok');
});

test('GET /dashboard/summary returns aggregated KPIs', { skip: !baseUrl || !authToken }, async () => {
  const res = await fetch(`${baseUrl}/dashboard/summary`, {
    headers: { Authorization: `Bearer ${authToken}` },
  });
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(typeof body.data?.activeOrdersCount, 'number');
  assert.equal(typeof body.data?.netCollectedPaise, 'number');
});

test('GET /payments requires auth', { skip: !baseUrl }, async () => {
  const res = await fetch(`${baseUrl}/payments`);
  assert.equal(res.status, 401);
});
