import { test, expect } from '@playwright/test';

test.describe('Release-readiness smoke checks', () => {
  test('never sends requests to api.qrserver.com on public routes', async ({ page }) => {
    const blockedRequests = [];
    page.on('request', (req) => {
      if (new URL(req.url()).hostname === 'api.qrserver.com') {
        blockedRequests.push(req.url());
      }
    });

    await page.goto('/');
    await page.waitForLoadState('networkidle');
    expect(blockedRequests).toEqual([]);
  });
});
