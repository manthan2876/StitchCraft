import { test, expect } from '@playwright/test';
import process from 'node:process';

test.describe('anonymous browser flows', () => {
  test.use({ storageState: { cookies: [], origins: [] } });

  test('login page submits credentials and reaches the dashboard', async ({ page }) => {
    const email = process.env.TEST_EMAIL;
    const password = process.env.TEST_PASSWORD;
    test.skip(!email || !password, 'TEST_EMAIL and TEST_PASSWORD are required');

    await page.goto('/login');
    await expect(page).toHaveURL(/\/login$/);
    await expect(page.getByRole('heading', { name: 'StitchCraft ERP' })).toBeVisible();

    const emailInput = page.locator('input[type="email"]');
    const passwordInput = page.locator('input[type="password"]');
    await emailInput.fill(email);
    await passwordInput.fill(password);
    const loginResponsePromise = page.waitForResponse((response) =>
      response.request().method() === 'POST' && response.url().endsWith('/auth/login'),
    );
    await page.getByRole('button', { name: /sign in|logging in/i }).click();

    let loginResponse;
    try {
      loginResponse = await loginResponsePromise;
    } catch (error) {
      await Promise.allSettled([emailInput.fill(''), passwordInput.fill('')]);
      throw error;
    }
    await Promise.allSettled([emailInput.fill(''), passwordInput.fill('')]);
    expect(loginResponse.status()).toBe(200);
    await expect(page).toHaveURL(/\/dashboard$/, { timeout: 15_000 });
    await expect(page.getByText(/total customers|कुल ग्राहक|કુલ ગ્રાહકો/i)).toBeVisible();
  });

  test('forgot password page shows recovery content and email input', async ({ page }) => {
    await page.goto('/forgot-password');
    await expect(page.getByText(/password recovery|पासवर्ड रिकवरी|પાસવર્ડ પુનઃપ્રાપ્તિ/i)).toBeVisible();
    await expect(page.locator('input[type="email"]')).toBeVisible();
  });

  test('unknown route renders the 404 page', async ({ page }) => {
    await page.goto('/qa-route-that-does-not-exist');
    await expect(page.getByRole('heading', { name: '404' })).toBeVisible();
    await expect(page.getByRole('heading', { name: /stitch pattern snapped|सिलाई पैटर्न टूट गया|સિલાઈ પેટર્ન તૂટી ગઈ/i })).toBeVisible();
  });
});

test('API-authenticated session state restores the dashboard', async ({ page }) => {
  test.skip(!process.env.TEST_EMAIL || !process.env.TEST_PASSWORD, 'TEST_EMAIL and TEST_PASSWORD are required');

  await page.goto('/dashboard');
  await expect(page).toHaveURL(/\/dashboard$/);
  await expect(page.getByText(/total customers|कुल ग्राहक|કુલ ગ્રાહકો/i)).toBeVisible();
});
