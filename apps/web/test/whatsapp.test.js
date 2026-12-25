import test from 'node:test';
import assert from 'node:assert/strict';
import {
  formatWhatsAppPhone,
  buildWhatsAppUrl,
  buildGreetingMessage,
  buildOrderUpdateMessage,
} from '../src/utils/whatsapp.js';

test('formatWhatsAppPhone normalizes Indian and international numbers', () => {
  assert.equal(formatWhatsAppPhone('9876543210'), '919876543210');
  assert.equal(formatWhatsAppPhone('+91 98765-43210'), '919876543210');
  assert.equal(formatWhatsAppPhone('09876543210'), '919876543210');
  assert.equal(formatWhatsAppPhone('+44 7911 123456'), '447911123456');
});

test('formatWhatsAppPhone rejects empty, short, and all-zero numbers', () => {
  assert.equal(formatWhatsAppPhone(''), null);
  assert.equal(formatWhatsAppPhone(null), null);
  assert.equal(formatWhatsAppPhone('12345'), null);
  assert.equal(formatWhatsAppPhone('0000000000'), null);
});

test('buildWhatsAppUrl omits empty text query and encodes non-empty message', () => {
  assert.equal(buildWhatsAppUrl('9876543210'), 'https://wa.me/919876543210');
  assert.equal(
    buildWhatsAppUrl('9876543210', '   '),
    'https://wa.me/919876543210',
  );
  assert.equal(
    buildWhatsAppUrl('+91 98765 43210', 'Hello World!'),
    'https://wa.me/919876543210?text=Hello%20World!',
  );
  assert.equal(buildWhatsAppUrl('0000000000', 'Hi'), null);
});

test('buildOrderUpdateMessage generates status-aware messages with optional balance', () => {
  const ready = buildOrderUpdateMessage({
    customerName: 'Asha',
    orderId: 'ORD-101',
    status: 'Ready',
    balanceAmount: 500,
  });
  assert.match(ready, /Asha/);
  assert.match(ready, /order #ORD-101/);
  assert.match(ready, /ready for trial \/ pickup/i);
  assert.match(ready, /Pending balance: ₹500/);

  const cancelled = buildOrderUpdateMessage({
    customerName: 'Asha',
    orderId: 'ORD-102',
    status: 'Cancelled',
    balanceAmount: 500,
  });
  assert.match(cancelled, /cancelled/i);
  assert.doesNotMatch(cancelled, /Pending balance/);
});

test('buildGreetingMessage and buildOrderUpdateMessage support Hindi and Gujarati', () => {
  assert.match(buildGreetingMessage({ customerName: 'Ravi', language: 'hi' }), /नमस्ते Ravi/);
  assert.match(buildGreetingMessage({ customerName: 'Ravi', language: 'gu' }), /નમસ્તે Ravi/);

  const hiReady = buildOrderUpdateMessage({
    customerName: 'Ravi',
    orderId: 'ORD-301',
    status: 'Ready',
    balanceAmount: 450,
    language: 'hi',
  });
  assert.match(hiReady, /#ORD-301/);
  assert.match(hiReady, /तैयार/);
  assert.match(hiReady, /शेष राशि: ₹450/);

  const guReady = buildOrderUpdateMessage({
    customerName: 'Ravi',
    orderId: 'ORD-301',
    status: 'Ready',
    balanceAmount: 450,
    language: 'gu',
  });
  assert.match(guReady, /#ORD-301/);
  assert.match(guReady, /તૈયાર/);
  assert.match(guReady, /બાકી રકમ: ₹450/);
});

test('buildOrderUpdateMessage appends localized public invoice link when provided', () => {
  const url = 'https://stitchcraft.example/invoice/share/tok123';
  assert.match(
    buildOrderUpdateMessage({ orderId: 'ORD-1', status: 'Ready', invoiceUrl: url, language: 'en' }),
    /View bill online: https:\/\/stitchcraft\.example\/invoice\/share\/tok123/,
  );
  assert.match(
    buildOrderUpdateMessage({ orderId: 'ORD-1', status: 'Ready', invoiceUrl: url, language: 'hi' }),
    /बिल ऑनलाइन देखें: https:\/\/stitchcraft\.example\/invoice\/share\/tok123/,
  );
  assert.match(
    buildOrderUpdateMessage({ orderId: 'ORD-1', status: 'Ready', invoiceUrl: url, language: 'gu' }),
    /બિલ ઓનલાઈન જુઓ: https:\/\/stitchcraft\.example\/invoice\/share\/tok123/,
  );
});
