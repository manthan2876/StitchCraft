import test from 'node:test';
import assert from 'node:assert/strict';
import {
  calculateOrderTotalPaise,
  todayIsoInIst,
} from '../src/utils/dateAndTotals.js';
import { isNonNegativePaise, isPositivePaise } from '../src/config/validation.js';
import { getOwnedPath, validateUploadRequest } from '../src/controllers/uploadController.js';

test('calculateOrderTotalPaise sums price + lining and skips cancelled/deleted garments', () => {
  const total = calculateOrderTotalPaise([
    { pricePaise: 50000, liningPaise: 15000, status: 'pending' },
    { price_paise: 30000, lining_paise: 0, status: 'stitching' },
    { pricePaise: 40000, liningPaise: 10000, status: 'cancelled' },
    { pricePaise: 20000, liningPaise: 0, status: 'pending', deleted_at: '2026-12-25T00:00:00Z' },
  ]);
  assert.equal(total, 95000);
});

test('todayIsoInIst uses Asia/Kolkata instead of UTC before 5:30 AM IST', () => {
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

test('validateUploadRequest enforces v3 shop, bucket, folder, size, and MIME type', () => {
  assert.equal(
    validateUploadRequest({
      bucketName: 'maap-images',
      mimeType: 'image/jpeg',
      fileSize: 1024,
      shopId: 'shop-1',
      entityType: 'garments',
    }).ok,
    true,
  );
  assert.equal(
    validateUploadRequest({
      bucketName: 'profile-images',
      mimeType: 'image/png',
      fileSize: 2048,
      shopId: 'shop-1',
      entityType: 'shops',
    }).ok,
    true,
  );
  assert.equal(
    validateUploadRequest({
      bucketName: 'maap-images',
      mimeType: 'image/webp',
      fileSize: 2048,
      shopId: 'shop-1',
      entityType: 'garment_types',
    }).ok,
    true,
  );
  assert.equal(
    validateUploadRequest({
      bucketName: 'maap-images',
      mimeType: 'image/jpeg',
      fileSize: 1024,
      shopId: 'shop-1',
      entityType: 'expenses',
    }).ok,
    false,
  );
  assert.equal(
    validateUploadRequest({
      bucketName: 'public-bucket',
      mimeType: 'image/jpeg',
      fileSize: 1024,
      shopId: 'shop-1',
      entityType: 'garments',
    }).ok,
    false,
  );
  assert.equal(
    validateUploadRequest({
      bucketName: 'maap-images',
      mimeType: 'text/html',
      fileSize: 1024,
      shopId: 'shop-1',
      entityType: 'garments',
    }).ok,
    false,
  );
});

test('getOwnedPath scopes files to shopId and v3 folder', () => {
  const result = getOwnedPath('shop-abc', 'cloth.jpg', 'image/jpeg', 'garments');
  assert.ok(result);
  assert.ok(result.storagePath.startsWith('shop-abc/garments/'));
  assert.ok(result.storagePath.endsWith('.jpg'));
  assert.equal(getOwnedPath('shop-abc', 'x.jpg', 'image/jpeg', 'repair_jobs'), null);
});
