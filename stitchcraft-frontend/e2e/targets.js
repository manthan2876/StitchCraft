import process from 'node:process';

const LOCAL_WEB_URL = 'http://127.0.0.1:5173';
const LOCAL_API_URL = 'http://127.0.0.1:5000/api';

export const isLocalUrl = (value) => {
  const hostname = new URL(value).hostname.replace(/^\[|\]$/g, '');
  return ['localhost', '127.0.0.1', '::1'].includes(hostname);
};

export const resolveTargets = () => {
  const allowRemote = process.env.ALLOW_REMOTE_E2E === '1';
  const webURL = process.env.WEB_URL?.trim() || LOCAL_WEB_URL;
  const apiURL = process.env.VITE_API_URL?.trim() || process.env.API_URL?.trim() || LOCAL_API_URL;

  for (const [name, value] of [['WEB_URL', webURL], ['API_URL', apiURL]]) {
    if (!isLocalUrl(value) && !allowRemote) {
      throw new Error(`${name} is remote. Set ALLOW_REMOTE_E2E=1 to explicitly allow remote E2E.`);
    }
  }

  return { webURL, apiURL };
};
