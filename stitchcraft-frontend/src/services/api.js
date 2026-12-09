const RAW_API_URL = import.meta.env.VITE_API_URL?.trim();
export const API_URL = RAW_API_URL ? RAW_API_URL.replace(/\/+$/, '') : '';

export const assertApiUrl = () => {
  if (!API_URL) {
    throw new Error('Missing VITE_API_URL environment configuration');
  }
  return API_URL;
};

const getHeaders = () => {
  const token = localStorage.getItem('stitchcraft_token');
  let shopId = null;
  try {
    const rawUser = localStorage.getItem('stitchcraft_user');
    if (rawUser) {
      const parsed = JSON.parse(rawUser);
      shopId = parsed?.shopId ? (typeof parsed.shopId === 'object' ? (parsed.shopId._id || parsed.shopId.id) : parsed.shopId) : null;
    }
  } catch {
    // Ignore JSON parse errors
  }
  return {
    'Content-Type': 'application/json',
    ...(token ? { Authorization: `Bearer ${token}` } : {}),
    ...(shopId ? { 'X-Shop-Id': String(shopId) } : {}),
  };
};

const handleResponse = async (res) => {
  if (res.status === 401) {
    localStorage.removeItem('stitchcraft_user');
    localStorage.removeItem('stitchcraft_token');
    if (!window.location.pathname.includes('/login') && !window.location.pathname.includes('/signup')) {
      window.location.href = '/login';
    }
  }
  if (!res.ok) {
    const err = await res.json().catch(() => ({}));
    const error = new Error(err.message || 'API request failed');
    error.status = res.status;
    throw error;
  }
  if (res.status === 204) return null;
  return res.json();
};

export const api = {
  getPublic: async (endpoint) => {
    const res = await fetch(`${assertApiUrl()}${endpoint}`, {
      method: 'GET',
      headers: {
        'Content-Type': 'application/json',
      },
    });
    return handleResponse(res);
  },
  get: async (endpoint) => {
    const res = await fetch(`${assertApiUrl()}${endpoint}`, { headers: getHeaders() });
    return handleResponse(res);
  },
  post: async (endpoint, body) => {
    const res = await fetch(`${assertApiUrl()}${endpoint}`, {
      method: 'POST',
      headers: getHeaders(),
      body: JSON.stringify(body)
    });
    return handleResponse(res);
  },
  put: async (endpoint, body) => {
    const res = await fetch(`${assertApiUrl()}${endpoint}`, {
      method: 'PUT',
      headers: getHeaders(),
      body: JSON.stringify(body)
    });
    return handleResponse(res);
  },
  delete: async (endpoint) => {
    const res = await fetch(`${assertApiUrl()}${endpoint}`, {
      method: 'DELETE',
      headers: getHeaders()
    });
    return handleResponse(res);
  },
};
