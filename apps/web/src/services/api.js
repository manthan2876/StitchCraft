import supabase from './supabase.js';

const RAW_API_URL = import.meta.env.VITE_API_URL?.trim();
export const API_URL = RAW_API_URL ? RAW_API_URL.replace(/\/+$/, '') : '';

export const assertApiUrl = () => {
  if (!API_URL) {
    throw new Error('Missing VITE_API_URL environment configuration');
  }
  return API_URL;
};

const getHeaders = async () => {
  const { data: { session } } = await supabase.auth.getSession();
  return {
    'Content-Type': 'application/json',
    ...(session?.access_token ? { Authorization: `Bearer ${session.access_token}` } : {}),
  };
};

const redirectToLogin = () => {
  const path = window.location.pathname;
  if (
    !path.includes('/login') &&
    !path.includes('/signup') &&
    !path.includes('/invoice') &&
    !path.includes('/forgot-password') &&
    !path.includes('/reset-password')
  ) {
    window.location.href = '/login';
  }
};

const parseError = async (res) => {
  const payload = await res.json().catch(() => ({}));
  const message = payload?.error?.message || payload?.message || 'API request failed';
  const error = new Error(message);
  error.status = res.status;
  error.code = payload?.error?.code;
  if (payload?.error?.serverRow !== undefined) {
    error.serverRow = payload.error.serverRow;
  }
  return error;
};

const request = async (method, endpoint, body, retried = false) => {
  const headers = await getHeaders();
  const res = await fetch(`${assertApiUrl()}${endpoint}`, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });

  if (res.status === 401 && !retried) {
    const { data: { session } } = await supabase.auth.getSession();
    if (session) {
      const { error } = await supabase.auth.refreshSession();
      if (!error) return request(method, endpoint, body, true);
    }
    localStorage.removeItem('stitchcraft_user');
    redirectToLogin();
  }

  if (!res.ok) throw await parseError(res);
  if (res.status === 204) return null;
  return res.json();
};

const publicRequest = async (method, endpoint) => {
  const res = await fetch(`${assertApiUrl()}${endpoint}`, {
    method,
    headers: { 'Content-Type': 'application/json' },
  });
  if (!res.ok) throw await parseError(res);
  if (res.status === 204) return null;
  return res.json();
};

export const api = {
  getPublic: (endpoint) => publicRequest('GET', endpoint),
  get: (endpoint) => request('GET', endpoint),
  post: (endpoint, body) => request('POST', endpoint, body),
  put: (endpoint, body) => request('PUT', endpoint, body),
  patch: (endpoint, body) => request('PATCH', endpoint, body),
  delete: (endpoint, body) => request('DELETE', endpoint, body),
};
