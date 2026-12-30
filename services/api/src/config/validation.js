export const STATUS_VALUES = [
  'pending',
  'stitching',
  'ready',
  'delivered',
  'cancelled',
];

export const PAYMENT_KINDS = ['advance', 'payment', 'refund'];

export const GARMENT_CREATE_FIELDS = [
  'orderId',
  'tagNo',
  'garmentType',
  'dueDate',
  'status',
  'urgent',
  'pricePaise',
  'liningPaise',
  'hasSample',
  'notes',
];

export const GARMENT_UPDATE_FIELDS = [
  'status',
  'dueDate',
  'urgent',
  'hasSample',
  'pricePaise',
  'notes',
  'liningPaise',
  'sampleReturnedAt',
  'deliveredAt',
  'version',
];

export const ORDER_CREATE_FIELDS = [
  'customerId',
  'totalPaise',
  'advancePaise',
  'method',
  'garments',
];

export const ORDER_UPDATE_FIELDS = ['customerId', 'totalPaise', 'notes', 'version'];

export const PAYMENT_FIELDS = ['kind', 'amountPaise', 'method', 'version'];

export const requiredFields = (body, fields) => {
  const missing = fields.filter((f) => body[f] === undefined || body[f] === null || body[f] === '');
  return missing;
};

export const isPositivePaise = (value) =>
  Number.isInteger(value) && value > 0;

export const isNonNegativePaise = (value) =>
  Number.isInteger(value) && value >= 0;

export const isValidStatus = (value) => STATUS_VALUES.includes(value);

export const isValidPaymentKind = (value) => PAYMENT_KINDS.includes(value);

export const apiError = (code, message, { status = 400, details = [] } = {}) => {
  const error = new Error(message);
  error.statusCode = status;
  error.code = code;
  error.details = details;
  return error;
};
