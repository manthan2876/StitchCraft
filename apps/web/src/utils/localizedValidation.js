import { EMAIL_REGEX, PHONE_REGEX } from './formValidators.js';

/**
 * Replaces `{key}` placeholders in a translation string.
 */
export const interpolate = (template, vars = {}) => {
  if (!template) return '';
  return String(template).replace(/\{(\w+)\}/g, (_, key) =>
    vars[key] !== undefined && vars[key] !== null ? String(vars[key]) : '',
  );
};

/**
 * Maps common API / network error messages to localized strings.
 * Falls back to the server message or `errGeneric`.
 */
export const formatLocalizedApiError = (err, t) => {
  const tr = (key, fallback) => {
    const val = t ? t(key) : key;
    return !val || val === key ? fallback : val;
  };

  const status = err?.status ?? err?.response?.status;
  const rawMessage = String(
    err?.response?.data?.message || err?.response?.data?.error?.message || err?.message || '',
  ).trim();
  const lower = rawMessage.toLowerCase();

  if (
    status === 0 ||
    err?.name === 'TypeError' ||
    lower.includes('failed to fetch') ||
    lower.includes('network error') ||
    lower.includes('networkerror')
  ) {
    return tr('errNetwork', 'Network error. Please check your internet connection and try again.');
  }

  if (
    lower.includes('invalid login credentials') ||
    lower.includes('invalid email or password') ||
    lower.includes('invalid credentials')
  ) {
    return tr('errInvalidCredentials', 'Invalid email or password. Please try again.');
  }

  if (
    status === 409 &&
    (lower.includes('phone') || lower.includes('duplicate') || lower.includes('already exists'))
  ) {
    return tr('errDuplicatePhone', 'A customer with this phone number already exists.');
  }

  if (status === 401 || lower.includes('jwt expired') || lower.includes('session expired')) {
    return tr('errUnauthorized', 'Your session has expired. Please sign in again.');
  }

  return rawMessage || tr('errGeneric', 'Something went wrong. Please try again.');
};

/**
 * Creates a suite of localized field validators backed by a `t(key)` translator.
 */
export const createLocalizedValidators = (t) => {
  const tr = (key, fallback, vars = {}) => {
    const raw = t ? t(key) : key;
    const template = !raw || raw === key ? fallback : raw;
    return interpolate(template, vars);
  };

  return {
    validateRequired: (value, fieldLabel) => {
      const field = fieldLabel || tr('fieldDefault', 'This field');
      if (value === undefined || value === null || String(value).trim().length === 0) {
        return tr('valRequired', '{field} is required.', { field });
      }
      return '';
    },

    validateMinLength: (value, minLen = 2, fieldLabel) => {
      const field = fieldLabel || tr('fieldDefault', 'This field');
      if (!value || String(value).trim().length < minLen) {
        return tr('valMinLength', '{field} must be at least {min} characters.', {
          field,
          min: minLen,
        });
      }
      return '';
    },

    validateMaxLength: (value, maxLen = 300, fieldLabel) => {
      const field = fieldLabel || tr('fieldDefault', 'This field');
      if (value && String(value).length > maxLen) {
        return tr('valMaxLength', '{field} cannot exceed {max} characters.', {
          field,
          max: maxLen,
        });
      }
      return '';
    },

    validateEmail: (email, required = true) => {
      if (!email || !String(email).trim()) {
        return required ? tr('valEmailRequired', 'Email address is required.') : '';
      }
      const cleanEmail = String(email).trim();
      if (cleanEmail.length > 254 || !EMAIL_REGEX.test(cleanEmail)) {
        return tr('valEmailInvalid', 'Please enter a valid email address.');
      }
      return '';
    },

    validatePhone: (phone, required = true) => {
      if (!phone || !String(phone).trim()) {
        return required ? tr('valPhoneRequired', 'Phone number is required.') : '';
      }
      const cleanPhone = String(phone).replace(/[\s-]/g, '');
      if (!PHONE_REGEX.test(cleanPhone)) {
        return tr('valPhoneInvalid', 'Phone number must contain between 10 and 15 digits.');
      }
      return '';
    },

    validateNumber: (value, fieldLabel, { allowZero = true, min, max } = {}) => {
      const field = fieldLabel || tr('fieldAmount', 'Amount');
      if (value === undefined || value === null || String(value).trim() === '') {
        return tr('valNumberRequired', '{field} is required.', { field });
      }
      const num = Number(value);
      if (Number.isNaN(num) || !Number.isFinite(num)) {
        return tr('valNumberInvalid', '{field} must be a valid number.', { field });
      }
      if (!allowZero && num <= 0) {
        return tr('valNumberPositive', '{field} must be greater than 0.', { field });
      }
      if (allowZero && num < 0) {
        return tr('valNumberNegative', '{field} cannot be negative.', { field });
      }
      if (min !== undefined && num < min) {
        return tr('valNumberMin', '{field} must be at least {min}.', { field, min });
      }
      if (max !== undefined && num > max) {
        return tr('valNumberMax', '{field} cannot exceed {max}.', { field, max });
      }
      return '';
    },

    validateDate: (dateStr, fieldLabel, { notPast = false } = {}) => {
      const field = fieldLabel || tr('fieldDueDate', 'Date');
      if (!dateStr) {
        return tr('valDateRequired', '{field} is required.', { field });
      }
      const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dateStr).trim());
      const d = match
        ? new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]))
        : new Date(dateStr);
      if (Number.isNaN(d.getTime())) {
        return tr('valDateInvalid', 'Please select a valid date.');
      }
      if (notPast) {
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        if (d < today) {
          return tr('valDateNotPast', '{field} cannot be in the past.', { field });
        }
      }
      return '';
    },

    validatePassword: (password, minLen = 6) => {
      if (!password) {
        return tr('valPasswordRequired', 'Password is required.');
      }
      if (password.length < minLen) {
        return tr('valPasswordMinLength', 'Password must be at least {min} characters long.', {
          min: minLen,
        });
      }
      return '';
    },

    validatePasswordMatch: (password, confirmPassword) => {
      if (password !== confirmPassword) {
        return tr('valPasswordMismatch', 'Passwords do not match.');
      }
      return '';
    },

    formatApiError: (err) => formatLocalizedApiError(err, t),
  };
};
