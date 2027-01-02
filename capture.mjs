import { createRequire } from 'node:module'
import { join } from 'node:path'
import { mkdir } from 'node:fs/promises'

const url = process.env.CAPTURE_URL
const output = process.env.CAPTURE_DIR
if (!url || !output) {
  console.error('Set CAPTURE_URL and CAPTURE_DIR.')
  process.exit(1)
}

const runtime = join(process.env.HOME, '.local/share/omgithub-playwright')
const require = createRequire(join(runtime, 'package.json'))
const { chromium } = require('playwright')
const transient = error => Object.assign(error, { exitCode: 75 })
let browser
try {
  await mkdir(output, { recursive: true })
  browser = await chromium.launch({
    executablePath: process.env.CHROMIUM_EXECUTABLE || '/usr/bin/chromium',
    headless: true,
    args: ['--no-sandbox', '--disable-dev-shm-usage']
  }).catch(error => { throw transient(error) })

  for (const [name, width, height, isMobile] of [
    ['desktop', 1280, 800, false],
    ['mobile', 390, 844, true]
  ]) {
    const page = await browser.newPage({
      viewport: { width, height },
      deviceScaleFactor: 1,
      isMobile,
      hasTouch: isMobile
    }).catch(error => { throw transient(error) })
    page.setDefaultTimeout(20000)
    const response = await page.goto(url, { waitUntil: 'load', timeout: 45000 }).catch(error => { throw transient(error) })
    if (!response?.ok()) {
      const status = response?.status()
      const error = new Error(`Preview navigation failed with HTTP ${status ?? 'no response'}: ${url}`)
      error.exitCode = !status || [408, 429, 500, 502, 503, 504].includes(status) ? 75 : 1
      throw error
    }

    // Wait for actual game UI, and fail hard if this is not the rendered market game.
    await page.locator('.game').waitFor({ state: 'visible' })
    await page.locator('.products .item').first().waitFor({ state: 'visible' })
    const valid = await page.evaluate(() =>
      document.title === 'Marktplatz' &&
      document.querySelectorAll('.products .item').length === 5 &&
      Boolean(document.querySelector('#sell')) &&
      Boolean(document.querySelector('#priceSlider')) &&
      document.querySelectorAll('.shop-item .shop-price').length === 5 &&
      document.querySelector('#money')?.textContent.trim() === '20' &&
      document.querySelector('#shopMoney')?.textContent.trim() === '20 €'
    )
    if (!valid) throw new Error(`Rendered game checks failed in ${name} view.`)
    await page.screenshot({ path: join(output, `final-${name}.png`), fullPage: false })
    console.log(`Saved ${name} capture: ${join(output, `final-${name}.png`)}`)
    await page.close()
  }
} catch (error) {
  console.error(error)
  process.exitCode = error.exitCode || 1
} finally {
  if (browser) {
    try { await browser.close() } catch (error) {
      console.error(error)
      process.exitCode ||= 75
    }
  }
}
