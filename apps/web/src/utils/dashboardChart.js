import { paiseToRupees } from '../services/v1Adapters.js';

const DAY_KEYS = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'];

/**
 * Formats a Date as a local YYYY-MM-DD key.
 */
export const toLocalDateKey = (date) => {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
};

/**
 * Parses an order date safely into a local Date without UTC day-shift for YYYY-MM-DD strings.
 */
export const parseOrderDateLocal = (rawDate) => {
  if (!rawDate) return null;
  if (rawDate instanceof Date) {
    return Number.isNaN(rawDate.getTime()) ? null : rawDate;
  }
  const str = String(rawDate).trim();
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(str);
  if (match) {
    const [, y, m, d] = match;
    return new Date(Number(y), Number(m) - 1, Number(d));
  }
  const parsed = new Date(str);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
};

const COMPLETED_STATUSES = new Set(['ready', 'delivered']);

/**
 * Builds rolling last-7-days completed work totals (oldest -> today) and corresponding axis labels.
 * Counts garments only when their status is 'ready' or 'delivered', bucketed by completion date
 * (delivered_at if set, otherwise updated_at). Falls back to orders if no garments array is passed.
 */
export const buildLast7DaysSeries = (orders = [], referenceDate = new Date(), garments = null) => {
  const today = new Date(
    referenceDate.getFullYear(),
    referenceDate.getMonth(),
    referenceDate.getDate(),
  );

  const values = [0, 0, 0, 0, 0, 0, 0];
  const labels = [];
  const indexByDateKey = new Map();

  for (let i = 0; i < 7; i++) {
    const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() - (6 - i));
    const dateKey = toLocalDateKey(d);
    indexByDateKey.set(dateKey, i);
    labels.push({
      key: DAY_KEYS[d.getDay()],
      dayNum: d.getDate(),
      dateKey,
    });
  }

  if (Array.isArray(garments)) {
    for (const garment of garments) {
      const status = String(garment?.status || '').toLowerCase();
      if (!COMPLETED_STATUSES.has(status)) continue;
      const rawDate = garment?.delivered_at || garment?.updated_at || garment?.created_at;
      const doneDate = parseOrderDateLocal(rawDate);
      if (!doneDate) continue;
      const idx = indexByDateKey.get(toLocalDateKey(doneDate));
      if (idx === undefined) continue;
      const totalPaise = Number(garment?.price_paise ?? 0) + Number(garment?.lining_paise ?? 0);
      values[idx] += paiseToRupees(totalPaise);
    }
    return { values: values.map((v) => Math.round(v * 100) / 100), labels };
  }

  for (const order of orders) {
    const rawDate = order?.ordered_on || order?.created_at;
    const orderDate = parseOrderDateLocal(rawDate);
    if (!orderDate) continue;
    const idx = indexByDateKey.get(toLocalDateKey(orderDate));
    if (idx === undefined) continue;
    values[idx] += paiseToRupees(order.total_paise);
  }

  return { values, labels };
};

/**
 * Builds rolling last-7-days net income totals (advance + payment - refund, oldest -> today).
 */
export const buildLast7DaysIncomeSeries = (payments = [], referenceDate = new Date()) => {
  const today = new Date(
    referenceDate.getFullYear(),
    referenceDate.getMonth(),
    referenceDate.getDate(),
  );

  const values = [0, 0, 0, 0, 0, 0, 0];
  const indexByDateKey = new Map();

  for (let i = 0; i < 7; i++) {
    const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() - (6 - i));
    indexByDateKey.set(toLocalDateKey(d), i);
  }

  for (const payment of payments) {
    const rawDate = payment?.paid_at || payment?.created_at || payment?.date;
    const payDate = parseOrderDateLocal(rawDate);
    if (!payDate) continue;
    const idx = indexByDateKey.get(toLocalDateKey(payDate));
    if (idx === undefined) continue;
    const amount = paiseToRupees(payment.amount_paise ?? 0);
    const kind = String(payment?.kind || 'payment').toLowerCase();
    values[idx] += kind === 'refund' ? -amount : amount;
  }

  return values.map((v) => (v < 0 ? 0 : Math.round(v * 100) / 100));
};
