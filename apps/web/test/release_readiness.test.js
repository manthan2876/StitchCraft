import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(__dirname, '..');

test('PublicInvoice.jsx renders UPI QR locally and never calls api.qrserver.com', () => {
  const src = fs.readFileSync(path.join(webRoot, 'src/pages/PublicInvoice.jsx'), 'utf8');
  assert.equal(src.includes('api.qrserver.com'), false, 'must not leak UPI URI to third-party QR service');
  assert.ok(src.includes("import QRCode from 'qrcode'"), 'must generate QR codes locally');
  assert.ok(src.includes('QRCode.toDataURL'), 'must render QR code to local data URL');
});

test('useOrderDetails.js prompts for cancelResolution when payments exist', () => {
  const src = fs.readFileSync(path.join(webRoot, 'src/features/orders/hooks/useOrderDetails.js'), 'utf8');
  assert.ok(src.includes('cancelResolution'), 'must send cancelResolution on paid order cancellation');
  assert.ok(src.includes('refund') && src.includes('forfeit') && src.includes('credit'));
});

test('useProfile.js wires JSON import dry-run and commit to /account/import', () => {
  const src = fs.readFileSync(path.join(webRoot, 'src/features/profile/hooks/useProfile.js'), 'utf8');
  assert.equal(src.includes('/auth/account/import-data'), false, 'must not call deprecated import path');
  assert.ok(src.includes("'/account/import'"), 'must call /account/import');
  assert.ok(src.includes('dryRun: true'), 'must perform dry-run preview before import');
  assert.ok(src.includes('dryRun: false'), 'must commit import with dryRun: false');
});
