// Pure StitchCraft v3 formatting helpers (zero legacy v2 adapters).

export const unwrapData = (response) => response?.data ?? response;

export const paiseToRupees = (paise) => {
  const value = Number(paise ?? 0);
  return Number.isFinite(value) ? value / 100 : 0;
};

export const rupeesToPaise = (rupees) => {
  const value = Number(rupees ?? 0);
  if (!Number.isFinite(value) || value < 0) return 0;
  return Math.round(value * 100);
};

export const formatOrderCode = (orderNo) => {
  const num = Number(orderNo);
  if (!Number.isFinite(num) || num <= 0) return 'ORD-0000';
  return `ORD-${String(Math.trunc(num)).padStart(4, '0')}`;
};

export const createClientUuid = () => {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0;
    const v = c === 'x' ? r : (r & 0x3) | 0x8;
    return v.toString(16);
  });
};
