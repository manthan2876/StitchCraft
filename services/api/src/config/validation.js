export const STATUS_VALUES = [
  'pending',
  'stitching',
  'ready',
  'delivered',
  'cancelled',
];

export const PAYMENT_KINDS = ['payment', 'refund'];

export const PAYMENT_METHODS = ['cash', 'upi', 'card', 'bank', 'other'];

export const LANGUAGES = ['gu', 'en', 'hi'];

export const CANCEL_RESOLUTIONS = ['refund', 'forfeit'];

export const requiredFields = (body, fields) => (
  fields.filter((f) => body[f] === undefined || body[f] === null || body[f] === '')
);

export const isPositivePaise = (value) => (
  Number.isInteger(value) && value > 0
);

export const isNonNegativePaise = (value) => (
  Number.isInteger(value) && value >= 0
);

export const isValidStatus = (value) => STATUS_VALUES.includes(value);

export const isValidPaymentKind = (value) => PAYMENT_KINDS.includes(value);

export const isValidPaymentMethod = (value) => PAYMENT_METHODS.includes(value);

export const isValidCancelResolution = (value) => CANCEL_RESOLUTIONS.includes(value);

export const isValidLanguage = (value) => LANGUAGES.includes(value);

export const isIsoDate = (value) => /^\d{4}-\d{2}-\d{2}$/.test(String(value || ''));

export const isUuid = (value) => (
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(value || ''))
);

export const apiError = (code, message, { status = 400, details = [], serverRow = undefined } = {}) => {
  const error = new Error(message);
  error.statusCode = status;
  error.code = code;
  error.details = details;
  if (serverRow !== undefined) error.serverRow = serverRow;
  return error;
};
