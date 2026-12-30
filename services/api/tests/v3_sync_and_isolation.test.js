import test from 'node:test';
import assert from 'node:assert/strict';
import {
  ENTITY_SET,
  sanitizeSyncPayload,
  sortMutationsParentFirst,
} from '../src/config/syncPolicy.js';
import {
  isValidCancelResolution,
  isValidLanguage,
  isValidPaymentKind,
  isValidPaymentMethod,
  isValidStatus,
} from '../src/config/validation.js';
import { formatOrderNo } from '../src/utils/identifiers.js';

test('v3 entity set contains only the 8 synced tenant tables (no legacy v2 tables)', () => {
  assert.deepEqual(
    [...ENTITY_SET].sort(),
    ['customers', 'garment_types', 'garments', 'households', 'measurements', 'orders', 'payments', 'shops'],
  );
  assert.equal(ENTITY_SET.has('expenses'), false);
  assert.equal(ENTITY_SET.has('garment_photos'), false);
  assert.equal(ENTITY_SET.has('garment_catalog'), false);
  assert.equal(ENTITY_SET.has('repair_jobs'), false);
});

test('sortMutationsParentFirst enforces strict parent-before-child ordering', () => {
  const unsorted = [
    { entity: 'payments', entityId: 'p1', createdAt: '2026-01-01T00:00:01Z' },
    { entity: 'garments', entityId: 'g1', createdAt: '2026-01-01T00:00:02Z' },
    { entity: 'orders', entityId: 'o1', createdAt: '2026-01-01T00:00:03Z' },
    { entity: 'measurements', entityId: 'm1', createdAt: '2026-01-01T00:00:04Z' },
    { entity: 'customers', entityId: 'c1', createdAt: '2026-01-01T00:00:05Z' },
    { entity: 'households', entityId: 'h1', createdAt: '2026-01-01T00:00:06Z' },
    { entity: 'shops', entityId: 's1', createdAt: '2026-01-01T00:00:07Z' },
  ];
  const sorted = sortMutationsParentFirst(unsorted).map((m) => m.entity);
  assert.deepEqual(sorted, [
    'shops',
    'households',
    'customers',
    'measurements',
    'orders',
    'garments',
    'payments',
  ]);
});

test('sanitizeSyncPayload strips protected server-owned fields', () => {
  const cleaned = sanitizeSyncPayload({
    name: 'Asha Patel',
    shop_id: 'attacker-shop',
    owner_id: 'attacker-owner',
    version: 99,
    seq: 999,
    order_no: 42,
    change_seq: 123,
    last_order_no: 500,
    notes: 'VIP',
  });
  assert.deepEqual(cleaned, { name: 'Asha Patel', notes: 'VIP' });
});

test('v3 validators enforce strict enum constraints', () => {
  assert.equal(isValidStatus('pending'), true);
  assert.equal(isValidStatus('stitching'), true);
  assert.equal(isValidStatus('ready'), true);
  assert.equal(isValidStatus('delivered'), true);
  assert.equal(isValidStatus('cancelled'), true);
  assert.equal(isValidStatus('archived'), false);

  assert.equal(isValidPaymentKind('payment'), true);
  assert.equal(isValidPaymentKind('refund'), true);
  assert.equal(isValidPaymentKind('advance'), false);

  assert.equal(isValidPaymentMethod('upi'), true);
  assert.equal(isValidPaymentMethod('bank'), true);
  assert.equal(isValidPaymentMethod('crypto'), false);

  assert.equal(isValidCancelResolution('refund'), true);
  assert.equal(isValidCancelResolution('forfeit'), true);
  assert.equal(isValidCancelResolution('credit'), false);

  assert.equal(isValidLanguage('gu'), true);
  assert.equal(isValidLanguage('en'), true);
  assert.equal(isValidLanguage('hi'), true);
  assert.equal(isValidLanguage('fr'), false);
});

test('formatOrderNo formats bigints as ORD-0001', () => {
  assert.equal(formatOrderNo(1), 'ORD-0001');
  assert.equal(formatOrderNo(42), 'ORD-0042');
  assert.equal(formatOrderNo(12345), 'ORD-12345');
  assert.equal(formatOrderNo(0), 'ORD-0000');
});
