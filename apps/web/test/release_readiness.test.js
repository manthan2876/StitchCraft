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

test('useOrderDetails.js prompts for v3 cancelResolution (refund or forfeit only)', () => {
  const src = fs.readFileSync(path.join(webRoot, 'src/features/orders/hooks/useOrderDetails.js'), 'utf8');
  assert.ok(src.includes('cancelResolution'), 'must send cancelResolution on order cancellation');
  assert.ok(src.includes('refund') && src.includes('forfeit'), 'must support refund and forfeit');
  assert.equal(src.includes("'credit'"), false, 'must not include removed credit resolution');
});

test('v1Adapters.js legacy adapter shim is removed', () => {
  assert.equal(fs.existsSync(path.join(webRoot, 'src/services/v1Adapters.js')), false);
});
