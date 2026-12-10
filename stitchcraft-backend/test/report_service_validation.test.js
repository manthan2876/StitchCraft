import test from 'node:test';
import assert from 'node:assert/strict';
import Order from '../models/Order.js';
import Transaction from '../models/Transaction.js';
import LedgerEntry from '../models/LedgerEntry.js';
import Payment from '../models/Payment.js';
import { generateMonthEndReport } from '../services/reportService.js';

test('month-end report defaults to the current month when no dates are provided', async (t) => {
  t.mock.timers.enable({ apis: ['Date'], now: new Date('2026-12-31T20:00:00.000Z') });
  t.mock.method(Order, 'find', async () => []);
  t.mock.method(Transaction, 'find', async () => []);
  t.mock.method(LedgerEntry, 'find', async () => []);
  t.mock.method(Payment, 'find', async () => []);

  const report = await generateMonthEndReport({ shopId: 'QA-shop' });

  assert.equal(report.period.start, '2027-01-01T00:00:00.000Z');
  assert.equal(report.period.end, '2027-01-31T23:59:59.999Z');
  assert.equal(report.period.label, 'January 2027');
});

test('month-end report rejects an out-of-range month with a client error', async () => {
  await assert.rejects(
    generateMonthEndReport({ shopId: 'QA-shop', month: '13' }),
    (error) => error.status === 400 && /month must be 1-12/.test(error.message),
  );
});

test('month-end report rejects invalid custom dates with a client error', async () => {
  await assert.rejects(
    generateMonthEndReport({ shopId: 'QA-shop', startDate: 'abc', endDate: '2026-12-10' }),
    (error) => error.status === 400 && /valid dates/.test(error.message),
  );
});
