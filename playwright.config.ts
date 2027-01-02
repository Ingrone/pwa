import { defineConfig } from '@playwright/test';

export default defineConfig({
  testDir: './test/web',
  use: {
    baseURL: 'http://127.0.0.1:4190',
    serviceWorkers: 'block',
    launchOptions: { executablePath: process.env.CHROMIUM_PATH },
  },
  webServer: {
    command:
      'python3 -m http.server 4190 --bind 127.0.0.1 --directory build/web',
    url: 'http://127.0.0.1:4190',
  },
});
