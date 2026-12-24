import { defineConfig, devices } from '@playwright/test';
import process from 'node:process';
import { isLocalUrl, resolveTargets } from './e2e/targets.js';

const { webURL, apiURL } = resolveTargets();
process.env.VITE_API_URL = apiURL;
process.env.VITE_SUPABASE_URL ||= process.env.SUPABASE_URL || '';
process.env.VITE_SUPABASE_ANON_KEY ||= process.env.SUPABASE_ANON_KEY || '';

export default defineConfig({
  testDir: './e2e',
  globalSetup: './e2e/global-setup.js',
  globalTeardown: './e2e/global-teardown.js',
  timeout: 30_000,
  expect: { timeout: 10_000 },
  fullyParallel: false,
  forbidOnly: !!process.env.CI,
  retries: 0,
  reporter: [['line']],
  use: {
    baseURL: webURL,
    storageState: 'e2e/.auth/user.json',
    trace: 'off',
    screenshot: 'off',
  },
  projects: [
    { name: 'desktop-chromium', use: { ...devices['Desktop Chrome'] } },
  ],
  webServer: isLocalUrl(webURL) ? {
    command: 'npm run dev -- --host 127.0.0.1',
    url: webURL,
    reuseExistingServer: true,
    timeout: 120_000,
  } : undefined,
});
