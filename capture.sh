#!/usr/bin/env bash
set -euo pipefail

: "${CAPTURE_URL:?Set CAPTURE_URL}" 
: "${CAPTURE_DIR:?Set CAPTURE_DIR}"

timed() {
  /usr/bin/time -p "$@"
}

timed mkdir -p "$CAPTURE_DIR"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAPTURE_URL="$CAPTURE_URL" CAPTURE_DIR="$CAPTURE_DIR" timed node <<'NODE'
const { mkdirSync, readFileSync } = require('node:fs')
const { join } = require('node:path')
const { createRequire } = require('node:module')

const url = process.env.CAPTURE_URL
const output = process.env.CAPTURE_DIR
mkdirSync(output, { recursive: true })

let browser
;(async () => {
try {
  const runtime = join(process.env.HOME, '.local/share/omgithub-playwright')
  const requireRuntime = createRequire(join(runtime, 'package.json'))
  const { chromium } = requireRuntime('playwright')
  const config = JSON.parse(readFileSync(join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'))
  if (process.platform === 'linux') process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim()

  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(error => {
    throw Object.assign(error, { exitCode: 75 })
  })

  for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height } }).catch(error => {
      throw Object.assign(error, { exitCode: 75 })
    })
    page.setDefaultTimeout(30000)

    const defects = []
    page.on('pageerror', error => defects.push(error.message))
    let response
    try {
      response = await page.goto(url, { waitUntil: 'load', timeout: 45000 })
    } catch (error) {
      throw Object.assign(error, { exitCode: 75 })
    }

    if (!response?.ok()) {
      const status = response?.status()
      const transient = !status || [408, 429, 500, 502, 503, 504].includes(status)
      throw Object.assign(new Error(`HTTP ${status || 'navigation failure'} loading ${url}`), { exitCode: transient ? 75 : 1 })
    }

    await page.waitForFunction(() => document.readyState === 'complete', null, { timeout: 30000 }).catch(error => {
      throw Object.assign(error, { exitCode: 1 })
    })

    await page.waitForTimeout(1500)
    const rendered = await page.evaluate(() => {
      const menu = document.querySelector('#menu')
      const hud = document.querySelector('#hud')
      const canvas = document.querySelector('canvas')
      return Boolean(
        (menu && getComputedStyle(menu).display !== 'none') ||
        (hud && getComputedStyle(hud).display !== 'none') ||
        (canvas && canvas.width > 0 && canvas.height > 0)
      )
    })
    if (!rendered) throw Object.assign(new Error(`Rendered app content not found at ${url}`), { exitCode: 1 })

    try {
      await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 })
    } catch (error) {
      if (error.name === 'TimeoutError' || !browser.isConnected()) throw Object.assign(error, { exitCode: 75 })
      throw Object.assign(error, { exitCode: 1 })
    }

    if (defects.length) throw Object.assign(new Error(`Rendering defect: ${defects.join('; ')}`), { exitCode: 1 })
    await page.close()
  }
} catch (error) {
  console.error(error)
  process.exitCode = error.exitCode || 1
} finally {
  if (browser) await browser.close().catch(error => {
    console.error(error)
    process.exitCode ||= 75
  })
}
})().catch(error => { console.error(error); process.exitCode ||= error.exitCode || 1 })
NODE
