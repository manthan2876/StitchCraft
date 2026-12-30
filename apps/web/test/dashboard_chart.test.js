import test from 'node:test';
import assert from 'node:assert/strict';
import { buildLast7DaysSeries, buildLast7DaysIncomeSeries } from '../src/utils/dashboardChart.js';

test('buildLast7DaysSeries computes rolling 7-day totals ending on reference date', () => {
  const ref = new Date(2026, 11, 28, 11, 5, 0); // Mon 28 Dec 2026
  const orders = [
    { ordered_on: '2026-12-21', total_paise: 99900 }, // 8th day (excluded)
    { ordered_on: '2026-12-22', total_paise: 50000 }, // day 0 (Tue 22) -> 500
    { ordered_on: '2026-12-25', total_paise: 120000 }, // day 3 (Fri 25) -> 1200
    { ordered_on: '2026-12-25', total_paise: 30000 }, // day 3 (Fri 25) -> +300
    { ordered_on: '2026-12-28', total_paise: 75000 }, // day 6 (Mon 28) -> 750
    { ordered_on: '2026-12-29', total_paise: 10000 }, // future (excluded)
  ];

  const { values, labels } = buildLast7DaysSeries(orders, ref);

  assert.deepEqual(values, [500, 0, 0, 1500, 0, 0, 750]);
  assert.deepEqual(
    labels.map((l) => `${l.key}-${l.dayNum}`),
    ['tue-22', 'wed-23', 'thu-24', 'fri-25', 'sat-26', 'sun-27', 'mon-28'],
  );
  assert.equal(labels[0].dateKey, '2026-12-22');
  assert.equal(labels[6].dateKey, '2026-12-28');
});

test('buildLast7DaysSeries handles empty orders and falls back to created_at', () => {
  const ref = new Date(2026, 11, 28, 12, 0, 0);
  const empty = buildLast7DaysSeries([], ref);
  assert.deepEqual(empty.values, [0, 0, 0, 0, 0, 0, 0]);
  assert.equal(empty.labels.length, 7);

  const created = new Date(2026, 11, 27, 15, 30, 0).toISOString();
  const res = buildLast7DaysSeries([{ created_at: created, total_paise: 40000 }], ref);
  assert.equal(res.values[5], 400);
});

test('buildLast7DaysIncomeSeries sums payments/advances and subtracts refunds per day', () => {
  const ref = new Date(2026, 11, 28, 12, 0, 0); // Mon 28 Dec 2026
  const payments = [
    { kind: 'payment', amount_paise: 80000, paid_at: '2026-12-21T10:00:00' }, // excluded
    { kind: 'advance', amount_paise: 50000, paid_at: '2026-12-22T09:00:00' }, // day 0 -> 500
    { kind: 'payment', amount_paise: 100000, paid_at: '2026-12-26T11:00:00' }, // day 4 -> 1000
    { kind: 'refund', amount_paise: 25000, paid_at: '2026-12-26T14:00:00' }, // day 4 -> -250
    { kind: 'payment', amount_paise: 60000, paid_at: '2026-12-28T10:00:00' }, // day 6 -> 600
  ];

  assert.deepEqual(
    buildLast7DaysIncomeSeries(payments, ref),
    [500, 0, 0, 0, 750, 0, 600],
  );
  assert.deepEqual(
    buildLast7DaysIncomeSeries([], ref),
    [0, 0, 0, 0, 0, 0, 0],
  );
});
