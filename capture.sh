#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence directory}"

/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node --input-type=module - <<'NODE'
import { readFileSync, mkdirSync } from 'node:fs'
import { join } from 'node:path'
import { createRequire } from 'node:module'
import { pathToFileURL } from 'node:url'
import captures from './.omgithub/scripts/wip-screenshots.cjs'
import { startForCapture } from './.omgithub/scripts/capture-start.mjs'

const runtime = join(process.env.HOME, '.local/share/omgithub-playwright')
const require = createRequire(join(runtime, 'package.json'))
const { chromium } = require('playwright')
captures.instrument({ chromium })
const config = JSON.parse(readFileSync(join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'))
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim()
const url = process.env.CAPTURE_URL
const output = process.env.CAPTURE_DIR
const transient = error => Object.assign(error, { exitCode: 75 })
let browser
let exitCode = 1
try {
  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(error => { throw transient(error) })
  for (const [name, width, height] of [['desktop', 1280, 800], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height } }).catch(error => { throw transient(error) })
    page.setDefaultTimeout(30000)
    const failures = []
    page.on('pageerror', error => failures.push(error.message))
    page.on('response', response => {
      try {
        if (response.status() >= 400 && new URL(response.url()).origin === new URL(url).origin) failures.push(`HTTP ${response.status()}: ${response.url()}`)
      } catch {}
    })
    const response = await page.goto(url, { waitUntil: 'load', timeout: 45000 }).catch(error => { throw transient(error) })
    if (!response?.ok()) {
      const error = new Error(`HTTP ${response?.status()} loading preview`)
      error.exitCode = !response || [408, 429, 500, 502, 503, 504].includes(response.status()) ? 75 : 1
      throw error
    }
    await page.locator('body').waitFor({ state: 'visible' })
    await page.waitForFunction(() => document.fonts.status === 'loaded')
    await page.waitForFunction(() => Boolean(document.body?.innerText.trim() || document.querySelector('canvas,svg,img')))
    const start = await startForCapture(page, {
      enabled: process.env.CAPTURE_AUTO_START !== 'false',
      selector: process.env.CAPTURE_START_SELECTOR || ''
    })
    console.log(`Capture ${name}: auto-start ${start.clicked ? 'clicked' : start.reason}`)
    await page.waitForTimeout(1000)
    await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 })
    if (process.env.CAPTURE_STRICT !== '0' && failures.length) throw new Error(`Preview rendering failed: ${failures.join('; ')}`)
    await page.close()
  }
  exitCode = 0
} catch (error) {
  console.error(error)
  exitCode = error.exitCode || 1
} finally {
  try { await browser?.close() } catch (error) { console.error(error); exitCode ||= 75 }
}
process.exitCode = exitCode
NODE
