import { defineConfig, devices } from '@playwright/test';

const baseURL = 'http://127.0.0.1:4173';
export default defineConfig({
  testDir: 'tests/browser',
  use: { baseURL, serviceWorkers: 'block', timezoneId: 'Europe/Oslo' },
  projects: [
    { name: 'desktop', use: { viewport: { width: 1280, height: 800 } } },
    { name: 'iphone', use: { ...devices['iPhone 14 Pro Max'], browserName: 'webkit' } },
    { name: 'mobile', use: { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true } },
  ],
  webServer: { command: 'node scripts/test-server.js', url: baseURL },
});
