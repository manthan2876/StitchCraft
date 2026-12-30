import test from 'node:test';
import assert from 'node:assert/strict';
import {
  calculateOrderTotalPaise,
  pickLowestFreeTag,
  todayIsoInIst,
} from '../src/utils/dateAndTotals.js';
import { isNonNegativePaise, isPositivePaise } from '../src/config/validation.js';
import { validateUploadRequest } from '../src/controllers/uploadController.js';

test('calculateOrderTotalPaise sums price + lining and skips cancelled/deleted garments', () => {
  const total = calculateOrderTotalPaise([
    { pricePaise: 50000, liningPaise: 15000, status: 'pending' },
    { price_paise: 30000, lining_paise: 0, status: 'stitching' },
    { pricePaise: 40000, liningPaise: 10000, status: 'cancelled' },
    { pricePaise: 20000, liningPaise: 0, status: 'pending', deleted_at: '2026-12-25T00:00:00Z' },
  ]);
  assert.equal(total, 95000);
});

test('pickLowestFreeTag reuses lowest available positive integer cloth tag', () => {
  assert.equal(pickLowestFreeTag([]), 1);
  assert.equal(pickLowestFreeTag([1, 2, 3]), 4);
  assert.equal(pickLowestFreeTag([1, 3, 4]), 2);
  assert.equal(pickLowestFreeTag([2, 3]), 1);
});

test('todayIsoInIst uses Asia/Kolkata instead of UTC before 5:30 AM IST', () => {
  // 2026-12-25 00:30 IST is 2026-12-24 19:00 UTC
  const instant = new Date('2026-12-24T19:00:00Z');
  assert.equal(todayIsoInIst(instant), '2026-12-25');
});

test('paise validation helpers reject negatives and floats', () => {
  assert.equal(isNonNegativePaise(0), true);
  assert.equal(isNonNegativePaise(500), true);
  assert.equal(isNonNegativePaise(-1), false);
  assert.equal(isNonNegativePaise(12.5), false);
  assert.equal(isPositivePaise(0), false);
  assert.equal(isPositivePaise(1), true);
});

test('validateUploadRequest enforces shop, bucket, size, and MIME type', () => {
  assert.equal(
    validateUploadRequest({
      bucketName: 'maap-images',
      mimeType: 'image/jpeg',
      fileSize: 1024,
      shopId: 'shop-1',
    }).ok,
    true,
  );
  assert.equal(
    validateUploadRequest({
      bucketName: 'public-bucket',
      mimeType: 'image/jpeg',
      fileSize: 1024,
      shopId: 'shop-1',
    }).ok,
    false,
  );
  assert.equal(
    validateUploadRequest({
      bucketName: 'maap-images',
      mimeType: 'text/html',
      fileSize: 1024,
      shopId: 'shop-1',
    }).ok,
    false,
  );
});
