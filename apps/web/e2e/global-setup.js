import { mkdir, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';
import { resolveTargets } from './targets.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const authDirectory = path.join(here, '.auth');
const authFile = path.join(authDirectory, 'user.json');

export default async function globalSetup() {
  const { webURL, apiURL } = resolveTargets();
  await rm(authDirectory, { recursive: true, force: true });
  const state = { cookies: [], origins: [] };
  const email = process.env.TEST_EMAIL;
  const password = process.env.TEST_PASSWORD;

  if (email && password) {
    const response = await fetch(new URL('auth/login', `${apiURL.replace(/\/+$/, '')}/`), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password }),
    });
    if (!response.ok) {
      throw new Error(`Playwright global setup login failed with HTTP ${response.status}`);
    }

    const user = await response.json();
    if (typeof user.token !== 'string' || !user.token) {
      throw new Error('Playwright global setup login response did not contain an access token');
    }
    state.origins.push({
      origin: new URL(webURL).origin,
      localStorage: [
        { name: 'stitchcraft_token', value: user.token },
        { name: 'stitchcraft_user', value: JSON.stringify(user) },
      ],
    });
  }

  await mkdir(authDirectory, { recursive: true, mode: 0o700 });
  await writeFile(authFile, JSON.stringify(state), { mode: 0o600 });
}
