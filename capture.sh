#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to an output directory}"
/usr/bin/time -p mkdir -p "$CAPTURE_DIR"

# Use the worker's installed Playwright package and system Chromium; this script
# owns the browser process it launches and always closes it before returning.
/usr/bin/time -p node - "$CAPTURE_URL" "$CAPTURE_DIR" <<'NODE'
const path = require('node:path');
const { createRequire } = require('node:module');
const runtime = path.join(process.env.HOME, '.local/share/omgithub-playwright');
const runtimeRequire = createRequire(path.join(runtime, 'package.json'));
const { chromium } = runtimeRequire('playwright');
const url = process.argv[2];
const output = path.resolve(process.argv[3]);
const transient = error => Object.assign(error, { exitCode: 75 });
(async () => {
  let browser;
  try {
    browser = await chromium.launch({
      headless: true,
      executablePath: process.env.CHROMIUM_EXECUTABLE || '/usr/bin/chromium',
      args: ['--no-sandbox', '--disable-dev-shm-usage', '--use-gl=swiftshader', '--enable-webgl']
    }).catch(error => { throw transient(error); });

    for (const [name, width, height, mobile] of [
      ['desktop', 1280, 800, false],
      ['mobile', 390, 844, true]
    ]) {
      const page = await browser.newPage({ viewport: { width, height }, isMobile: mobile, hasTouch: mobile });
      const pageErrors = [];
      page.on('pageerror', error => pageErrors.push(error.message));
      let response;
      try {
        response = await page.goto(url, { waitUntil: 'load', timeout: 45000 });
      } catch (error) {
        await page.close().catch(() => {});
        throw transient(error);
      }
      if (!response || !response.ok()) {
        const status = response?.status();
        await page.close().catch(() => {});
        if (!status || [408, 429, 500, 502, 503, 504].includes(status)) {
          throw transient(new Error(`Temporary navigation failure: HTTP ${status || 'unavailable'} at ${url}`));
        }
        throw new Error(`Preview returned HTTP ${status} at ${url}`);
      }
      try {
        await page.locator('body').waitFor({ state: 'visible', timeout: 15000 });
        await page.locator('#game canvas').waitFor({ state: 'visible', timeout: 20000 });
        await page.waitForFunction(() => {
          const canvas = document.querySelector('#game canvas');
          return canvas && canvas.width > 0 && canvas.height > 0 && document.querySelector('#play');
        }, undefined, { timeout: 20000 });
        // Enter gameplay so evidence shows the rendered neighborhood, not only its title screen.
        await page.locator('#play').click({ timeout: 10000 });
        await page.waitForTimeout(1400);
        if (pageErrors.length) throw new Error(`Browser rendering error: ${pageErrors.join('; ')}`);
        await page.screenshot({ path: path.join(output, `final-${name}.png`), timeout: 30000 });
        console.log(`Captured ${name} ${width}x${height}: ${path.join(output, `final-${name}.png`)}`);
      } catch (error) {
        await page.close().catch(() => {});
        if (error.exitCode) throw error;
        throw error;
      }
      await page.close();
    }
  } catch (error) {
    console.error(error);
    process.exitCode = error.exitCode || 1;
  } finally {
    if (browser) {
      try { await browser.close(); }
      catch (error) { console.error(error); process.exitCode ||= 75; }
    }
  }
})();
NODE
