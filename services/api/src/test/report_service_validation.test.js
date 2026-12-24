import test from 'node:test';
import assert from 'node:assert/strict';
import Order from '../models/Order.js';
import Transaction from '../models/Transaction.js';
import LedgerEntry from '../models/LedgerEntry.js';
import Payment from '../models/Payment.js';
import { generateMonthEndReport } from '../services/reportService.js';

test('month-end report defaults to the current month when no dates are provided', async (t) => {
  t.mock.timers.enable({ apis: ['Date'], now: new Date('2026-12-31T20:00:00.000Z') });
  const firstDayOrder = {
    createdAt: new Date('2026-12-31T18:30:00.000Z'),
    status: 'Incoming',
    apparelType: 'QA-Test Garment',
    price: 500,
  };
  t.mock.method(Order, 'find', async ({ createdAt }) => (
    firstDayOrder.createdAt >= createdAt.$gte && firstDayOrder.createdAt <= createdAt.$lte
      ? [firstDayOrder]
      : []
  ));
  t.mock.method(Transaction, 'find', async () => []);
  t.mock.method(LedgerEntry, 'find', async () => []);
  t.mock.method(Payment, 'find', async () => []);

  const report = await generateMonthEndReport({ shopId: 'QA-shop' });

  assert.equal(report.period.start, '2026-12-31T18:30:00.000Z');
  assert.equal(report.period.end, '2027-01-31T18:29:59.999Z');
  assert.equal(report.period.label, 'January 2027');
  assert.equal(report.production.totalBooked, 1);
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

test('custom date-only range includes all orders and payments from its final IST day', async (t) => {
  const orderOnEndDate = {
    createdAt: new Date('2026-12-10T18:00:00.000Z'),
    status: 'Ready',
    apparelType: 'QA-End-Date Garment',
    price: 500,
  };
  const orderAfterEndDate = {
    createdAt: new Date('2026-12-10T18:30:00.000Z'),
    status: 'Ready',
    apparelType: 'QA-Next-Day Garment',
    price: 700,
  };
  const paymentOnEndDate = {
    createdAt: new Date('2026-12-10T18:00:00.000Z'),
    type: 'Payment',
    amount: 125,
    paymentType: 'Cash',
  };
  const paymentAfterEndDate = {
    createdAt: new Date('2026-12-10T18:30:00.000Z'),
    type: 'Payment',
    amount: 250,
    paymentType: 'Cash',
  };
  let ledgerQuery;

  t.mock.method(Order, 'find', async ({ createdAt }) => (
    [orderOnEndDate, orderAfterEndDate].filter((order) =>
      order.createdAt >= createdAt.$gte && order.createdAt <= createdAt.$lte,
    )
  ));
  t.mock.method(Transaction, 'find', async ({ createdAt }) => (
    [paymentOnEndDate, paymentAfterEndDate].filter((payment) =>
      payment.createdAt >= createdAt.$gte && payment.createdAt <= createdAt.$lte,
    )
  ));
  t.mock.method(LedgerEntry, 'find', async (query) => {
    ledgerQuery = query;
    return [{ type: 'debit', category: 'expense', amount: 20 }];
  });
  t.mock.method(Payment, 'find', async () => []);

  const report = await generateMonthEndReport({
    shopId: 'QA-shop',
    startDate: '2026-12-01',
    endDate: '2026-12-10',
  });

  assert.equal(report.period.start, '2026-11-30T18:30:00.000Z');
  assert.equal(report.period.end, '2026-12-10T18:29:59.999Z');
  assert.equal(report.production.totalBooked, 1);
  assert.equal(report.financial.totalRevenue, 125);
  assert.equal(report.financial.totalExpenses, 20);
  assert.equal(ledgerQuery.date.$gte, '2026-12-01');
  assert.equal(ledgerQuery.date.$lte, '2026-12-10');
});
