/**
 * StitchCraft Month-End Financial & Production Reporting Service
 * ---------------------------------------------------------------------------
 * Computes period financial summaries, production breakdowns, and generates
 * RFC 4180 compliant CSV exports with integer-safe paise arithmetic.
 */

import Order from '../models/Order.js';
import Transaction from '../models/Transaction.js';
import LedgerEntry from '../models/LedgerEntry.js';
import Payment from '../models/Payment.js';
import { toCents, fromCents } from './financialService.js';

export const escapeCSV = (value) => {
  if (value === null || value === undefined) return '';
  const str = String(value);
  if (/[",\n\r]/.test(str)) {
    return `"${str.replace(/"/g, '""')}"`;
  }
  return str;
};

export const serializeReportToCSV = (report) => {
  const lines = [];

  // UTF-8 BOM for Excel and spreadsheet viewers
  const BOM = '\uFEFF';

  // Header Title
  lines.push(['STITCHCRAFT MONTH-END REPORT', report.period.label].map(escapeCSV).join(','));
  lines.push(['Generated At', report.generatedAt].map(escapeCSV).join(','));
  lines.push([]);

  // Section 1: Financial Summary
  lines.push(['--- FINANCIAL OVERVIEW ---'].map(escapeCSV).join(','));
  lines.push(['Metric', 'Amount (INR)'].map(escapeCSV).join(','));
  lines.push(['Total Revenue Collected', `₹${report.financial.totalRevenue.toFixed(2)}`].map(escapeCSV).join(','));
  lines.push(['Total Expenses Incurred', `₹${report.financial.totalExpenses.toFixed(2)}`].map(escapeCSV).join(','));
  lines.push(['Net Shop Profit / Loss', `₹${report.financial.netProfit.toFixed(2)}`].map(escapeCSV).join(','));
  lines.push(['Total Outstanding Udhar (Pending Balance)', `₹${report.financial.totalOutstandingUdhar.toFixed(2)}`].map(escapeCSV).join(','));
  lines.push([]);

  // Section 2: Payment Collection by Mode
  lines.push(['--- COLLECTIONS BY PAYMENT MODE ---'].map(escapeCSV).join(','));
  lines.push(['Payment Mode', 'Collected Amount (INR)'].map(escapeCSV).join(','));
  for (const [mode, amount] of Object.entries(report.financial.byMode)) {
    lines.push([mode.toUpperCase(), `₹${amount.toFixed(2)}`].map(escapeCSV).join(','));
  }
  lines.push([]);

  // Section 3: Production & Order Metrics
  lines.push(['--- PRODUCTION & ORDER METRICS ---'].map(escapeCSV).join(','));
  lines.push(['Metric', 'Count'].map(escapeCSV).join(','));
  lines.push(['Total Orders Booked', report.production.totalBooked].map(escapeCSV).join(','));
  lines.push(['Completed / Delivered', report.production.completed].map(escapeCSV).join(','));
  lines.push(['Active In-Progress', report.production.inProgress].map(escapeCSV).join(','));
  lines.push(['Cancelled Orders', report.production.cancelled].map(escapeCSV).join(','));
  lines.push([]);

  // Section 4: Garment Breakdown
  lines.push(['--- GARMENT CATEGORY BREAKDOWN ---'].map(escapeCSV).join(','));
  lines.push(['Garment Category', 'Quantity', 'Total Value (INR)', 'Avg Value (INR)'].map(escapeCSV).join(','));
  for (const [garment, stats] of Object.entries(report.garmentBreakdown)) {
    lines.push([
      garment,
      stats.count,
      `₹${stats.totalValue.toFixed(2)}`,
      `₹${stats.avgValue.toFixed(2)}`,
    ].map(escapeCSV).join(','));
  }

  return BOM + lines.join('\n');
};

const getIndianCalendarDate = (date) => {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: 'Asia/Kolkata',
    year: 'numeric',
    month: 'numeric',
    day: 'numeric',
  }).formatToParts(date);
  return {
    year: Number(parts.find((part) => part.type === 'year')?.value),
    month: Number(parts.find((part) => part.type === 'month')?.value),
    day: Number(parts.find((part) => part.type === 'day')?.value),
  };
};

const parseRangeBoundary = (value, endOfDay) => {
  const dateOnly = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (!dateOnly) return new Date(value);

  const date = new Date(`${value}T${endOfDay ? '23:59:59.999' : '00:00:00.000'}+05:30`);
  if (!Number.isFinite(date.getTime())) return date;

  const calendarDate = getIndianCalendarDate(date);
  const [, year, month, day] = dateOnly;
  if (
    calendarDate.year !== Number(year) ||
    calendarDate.month !== Number(month) ||
    calendarDate.day !== Number(day)
  ) {
    return new Date(Number.NaN);
  }
  return date;
};

const formatIndianCalendarDate = (date) => {
  const { year, month, day } = getIndianCalendarDate(date);
  return `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
};

export const generateMonthEndReport = async ({ shopId, year, month, startDate, endDate }) => {
  let periodStart;
  let periodEnd;
  let periodLabel;

  if (startDate !== undefined || endDate !== undefined) {
    if (typeof startDate !== 'string' || !startDate || typeof endDate !== 'string' || !endDate) {
      const error = new Error('startDate and endDate are both required');
      error.status = 400;
      throw error;
    }

    periodStart = parseRangeBoundary(startDate, false);
    periodEnd = parseRangeBoundary(endDate, true);
    if (!Number.isFinite(periodStart.getTime()) || !Number.isFinite(periodEnd.getTime())) {
      const error = new Error('startDate and endDate must be valid dates');
      error.status = 400;
      throw error;
    }
    if (periodStart > periodEnd) {
      const error = new Error('startDate must be before or equal to endDate');
      error.status = 400;
      throw error;
    }
    periodLabel = `${startDate} to ${endDate}`;
  } else {
    const currentPeriod = getIndianCalendarDate(new Date());
    const parsedYear = Number(year);
    const y = year === undefined || year === '' || !Number.isInteger(parsedYear) || parsedYear <= 2000 || parsedYear > 9999
      ? currentPeriod.year
      : parsedYear;
    const m = month === undefined || month === ''
      ? currentPeriod.month
      : Number(month);
    if (!Number.isInteger(m) || m < 1 || m > 12) {
      const error = new Error('month must be 1-12');
      error.status = 400;
      throw error;
    }

    const monthStart = `${y}-${String(m).padStart(2, '0')}-01`;
    const lastDay = new Date(Date.UTC(y, m, 0)).getUTCDate();
    const monthEnd = `${y}-${String(m).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}`;
    periodStart = parseRangeBoundary(monthStart, false);
    periodEnd = parseRangeBoundary(monthEnd, true);
    const monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    periodLabel = `${monthNames[m - 1] || m} ${y}`;
  }

  const startIso = periodStart.toISOString();
  const endIso = periodEnd.toISOString();
  const startDateStr = formatIndianCalendarDate(periodStart);
  const endDateStr = formatIndianCalendarDate(periodEnd);

  // Fetch orders, transactions, ledger entries in parallel
  const [orders, transactions, expenses, allShopPayments] = await Promise.all([
    Order.find({ shopId, createdAt: { $gte: periodStart, $lte: periodEnd } }),
    Transaction.find({ shopId, createdAt: { $gte: periodStart, $lte: periodEnd } }),
    LedgerEntry.find({ shopId, date: { $gte: startDateStr, $lte: endDateStr } }),
    Payment.find({ shopId }),
  ]);

  // 1. Financial calculations in integer paise/cents
  let revenueCents = 0;
  const modeCents = { cash: 0, upi: 0, card: 0, bankTransfer: 0, other: 0 };

  for (const tx of transactions) {
    if (tx.type === 'Payment') {
      const amountCents = toCents(tx.amount || 0);
      revenueCents += amountCents;

      const mode = (tx.paymentType || tx.payment_method || 'cash').toLowerCase();
      if (mode.includes('upi') || mode.includes('gpay') || mode.includes('phonepe')) {
        modeCents.upi += amountCents;
      } else if (mode.includes('card')) {
        modeCents.card += amountCents;
      } else if (mode.includes('bank') || mode.includes('transfer')) {
        modeCents.bankTransfer += amountCents;
      } else if (mode.includes('cash')) {
        modeCents.cash += amountCents;
      } else {
        modeCents.other += amountCents;
      }
    } else if (tx.type === 'Refund') {
      revenueCents -= toCents(tx.amount || 0);
    }
  }

  // 2. Expenses calculation
  let expenseCents = 0;
  for (const exp of expenses) {
    if (exp.type === 'debit' || exp.category === 'expense' || exp.category === 'wage') {
      expenseCents += toCents(exp.amount || 0);
    }
  }

  // 3. Outstanding Udhar (Shop-wide pending payment balances)
  let outstandingUdharCents = 0;
  for (const p of allShopPayments) {
    const bal = Number(p.balanceAmount || 0);
    if (bal > 0) {
      outstandingUdharCents += toCents(bal);
    }
  }

  // 4. Production & Garment Metrics
  let completed = 0;
  let inProgress = 0;
  let cancelled = 0;
  const garmentStats = {};

  for (const o of orders) {
    const st = (o.status || '').toLowerCase();
    if (st === 'cancelled') {
      cancelled++;
      continue;
    } else if (['ready', 'delivered'].includes(st)) {
      completed++;
    } else {
      inProgress++;
    }

    const gName = (o.apparelType || o.garmentType || 'Custom Garment').trim();
    if (!garmentStats[gName]) {
      garmentStats[gName] = { count: 0, totalCents: 0 };
    }
    garmentStats[gName].count++;
    garmentStats[gName].totalCents += toCents(o.price || 0);
  }

  const garmentBreakdown = {};
  for (const [g, stat] of Object.entries(garmentStats)) {
    const totalVal = fromCents(stat.totalCents);
    garmentBreakdown[g] = {
      count: stat.count,
      totalValue: totalVal,
      avgValue: stat.count > 0 ? Number((totalVal / stat.count).toFixed(2)) : 0,
    };
  }

  return {
    period: {
      label: periodLabel,
      start: startIso,
      end: endIso,
    },
    generatedAt: new Date().toISOString(),
    financial: {
      totalRevenue: fromCents(revenueCents),
      totalExpenses: fromCents(expenseCents),
      netProfit: fromCents(revenueCents - expenseCents),
      totalOutstandingUdhar: fromCents(outstandingUdharCents),
      byMode: {
        cash: fromCents(modeCents.cash),
        upi: fromCents(modeCents.upi),
        card: fromCents(modeCents.card),
        bankTransfer: fromCents(modeCents.bankTransfer),
        other: fromCents(modeCents.other),
      },
    },
    production: {
      totalBooked: orders.length,
      completed,
      inProgress,
      cancelled,
    },
    garmentBreakdown,
  };
};
