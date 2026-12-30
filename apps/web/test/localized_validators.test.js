import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createLocalizedValidators, formatLocalizedApiError } from '../src/utils/localizedValidation.js';

const loadLocale = (code) =>
  JSON.parse(fs.readFileSync(new URL(`../src/config/locales/${code}.json`, import.meta.url), 'utf8'));

const en = loadLocale('en');
const hi = loadLocale('hi');
const gu = loadLocale('gu');

const makeT = (dict) => (key) => dict[key] || en[key] || key;

test('createLocalizedValidators formats max/min errors in English, Hindi, and Gujarati with 0-9 digits', () => {
  const vEn = createLocalizedValidators(makeT(en));
  const vHi = createLocalizedValidators(makeT(hi));
  const vGu = createLocalizedValidators(makeT(gu));

  assert.equal(
    vEn.validateNumber('180', en.fieldAmount, { allowZero: false, min: 1, max: 170 }),
    'Amount cannot exceed 170.',
  );
  assert.match(
    vHi.validateNumber('180', hi.fieldAmount, { allowZero: false, min: 1, max: 170 }),
    /170/,
  );
  assert.match(
    vGu.validateNumber('180', gu.fieldAmount, { allowZero: false, min: 1, max: 170 }),
    /170/,
  );
  assert.doesNotMatch(
    vGu.validateNumber('180', gu.fieldAmount, { allowZero: false, min: 1, max: 170 }),
    /cannot exceed/i,
  );
});

test('createLocalizedValidators localizes email, phone, and password errors', () => {
  const vGu = createLocalizedValidators(makeT(gu));
  assert.equal(vGu.validateEmail('bad'), gu.valEmailInvalid);
  assert.equal(vGu.validatePhone('123'), gu.valPhoneInvalid);
  assert.equal(vGu.validatePassword('123', 6), gu.valPasswordMinLength.replace('{min}', '6'));
  assert.equal(vGu.validatePasswordMatch('abc123', 'xyz789'), gu.valPasswordMismatch);
});

test('formatLocalizedApiError maps common network and auth errors', () => {
  assert.equal(
    formatLocalizedApiError({ name: 'TypeError', message: 'Failed to fetch' }, makeT(gu)),
    gu.errNetwork,
  );
  assert.equal(
    formatLocalizedApiError({ message: 'Invalid login credentials' }, makeT(hi)),
    hi.errInvalidCredentials,
  );
  assert.equal(
    formatLocalizedApiError({ status: 409, message: 'Duplicate phone number' }, makeT(gu)),
    gu.errDuplicatePhone,
  );
  assert.equal(
    formatLocalizedApiError({ message: 'Custom server message' }, makeT(en)),
    'Custom server message',
  );
});

test('en, hi, and gu locales include all new validation and payment modal keys', () => {
  const requiredKeys = [
    'valRequired', 'valMinLength', 'valMaxLength',
    'valEmailRequired', 'valEmailInvalid',
    'valPhoneRequired', 'valPhoneInvalid',
    'valNumberRequired', 'valNumberInvalid', 'valNumberPositive', 'valNumberNegative', 'valNumberMin', 'valNumberMax',
    'valDateRequired', 'valDateInvalid', 'valDateNotPast',
    'valPasswordRequired', 'valPasswordMinLength', 'valPasswordMismatch',
    'valPleaseFixErrors', 'errNetwork', 'errInvalidCredentials', 'errDuplicatePhone', 'errUnauthorized', 'errGeneric',
    'recordPaymentDesc', 'amountReceived', 'maxAmountHint', 'paymentMode', 'confirmPayment', 'saving',
  ];
  for (const key of requiredKeys) {
    assert.ok(en[key], `Missing en.${key}`);
    assert.ok(hi[key], `Missing hi.${key}`);
    assert.ok(gu[key], `Missing gu.${key}`);
  }
});
