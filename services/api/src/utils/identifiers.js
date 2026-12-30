export const isValidIdentifier = (value) => (
  typeof value === 'string' && value.trim().length > 0 && value.length <= 128
);

export const formatOrderNo = (orderNo) => {
  const num = Number(orderNo);
  if (!Number.isFinite(num) || num <= 0) return 'ORD-0000';
  return `ORD-${String(Math.trunc(num)).padStart(4, '0')}`;
};
