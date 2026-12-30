// Exercise the exact HTML staged for Pages. No project dependencies or public server.
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { readFile } from 'node:fs/promises'
import { createServer } from 'node:http'
import { createRequire } from 'node:module'
import { resolve } from 'node:path'

const [runtime, file] = process.argv.slice(2)
assert(runtime && file, 'Pass the playwright-core directory and the generated HTML file')
const { chromium } = createRequire(import.meta.url)(resolve(runtime))
const html = await readFile(file)
const server = createServer((request, response) => {
  if (request.method !== 'GET' || request.url !== '/batchwitness/') {
    response.writeHead(404).end()
    return
  }
  response.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' })
  response.end(html)
})
server.listen(0, '127.0.0.1')
await once(server, 'listening')
const url = 'http://127.0.0.1:' + server.address().port + '/batchwitness/'
const fixtures = ['first', 'runner-focus', 'runner-full', 'runner-day',
  'wheel-focus', 'wheel-exact', 'wheel-broad', 'paths']
const expected = ['cmake', 'g++', 'gradle']

async function exercise(browser, viewport) {
  const context = await browser.newContext({ viewport, acceptDownloads:true, serviceWorkers:'block' })
  const errors = []
  let documents = 0
  try {
    const page = await context.newPage()
    page.setDefaultTimeout(10000)
    page.on('pageerror', e => errors.push(e.message))
    page.on('console', m => { if (m.type() === 'error') errors.push(m.text()) })
    await context.route('**/*', async route => {
      const request = route.request()
      if (request.url() === url && request.resourceType() === 'document' && ++documents === 1) {
        return route.continue()
      }
      errors.push('Unexpected request ' + request.url().slice(0, 120))
      return route.abort()
    })
    const response = await page.goto(url)
    assert.equal(response.status(), 200)
    assert.deepEqual(await response.body(), html)
    const at = id => page.locator('#' + id)
    const text = id => at(id).innerText()
    const press = id => at(id).click()
    assert.deepEqual(errors, [])
    assert.equal(await at('case').inputValue(), 'first')
    assert.equal(await text('relation'), '有失效')
    assert.equal(await text('edits'), '+1')
    assert.deepEqual(await page.locator('#witness .wit:first-child code').allTextContents(), expected)
    assert.equal(await page.locator('#matrix tbody tr .result.yes').count(), 1)
    const chip = page.locator('#selected button[title="g++"]')
    await chip.click()
    assert.match(await text('answer'), /目标\s+x/)
    assert.equal(await text('relation'), '有失效')
    await chip.click()
    assert.match(await text('answer'), /目标\s+无/)
    await press('apply')
    assert.equal(await text('edits'), '+0')
    assert.match(await text('answer'), /目标\s+x/)
    await press('flip')
    assert.equal(await at('notice').isVisible(), true)
    const download = page.waitForEvent('download')
    await press('export')
    const saved = await download
    assert.equal(saved.suggestedFilename(), 'batchwitness-first-simulation-reverse.json')
    const data = JSON.parse(await readFile(await saved.path(), 'utf8'))
    assert.equal(data.format, 'batchwitness/experiment/1')
    assert.equal(data.orientation, 'after_to_before')
    assert.equal(data.simulatedRole, 'source')
    assert.deepEqual(data.patches.edits, [{ target:'x', add:['g++'] }])
    assert.deepEqual(data.selection.request, expected)
    assert(!data.original.after.find(row => row.id === 'x').items.includes('g++'))
    await press('reset')
    assert.equal(await at('notice').isVisible(), false)
    assert.equal(await text('edits'), '+1')
    await press('language')
    assert.equal(await text('relation'), 'Reduced')
    await press('open')
    const valid = await at('manifest').inputValue()
    await at('manifest').fill('{')
    await press('review')
    assert.match(await text('invalid'), /Input unchanged/)
    assert.equal(await at('editor').isVisible(), true)
    await at('manifest').fill(valid)
    await press('review')
    assert.equal(await at('editor').isVisible(), false)
    assert.equal(await at('case').inputValue(), 'custom')
    assert.equal(await text('relation'), 'Reduced')
    await at('case').selectOption('first')
    assert.deepEqual(await page.locator('#case option').evaluateAll(opts => opts.map(o => o.value)), fixtures)
    for (const key of fixtures) {
      await at('case').selectOption(key)
      assert.equal(await at('case').inputValue(), key)
      assert.equal(await at('notice').isVisible(), false)
      assert.match(await text('relation'), /^(Reduced|Expanded|Both|Equivalent)$/)
      assert((await text('scopeTitle')).trim())
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth),
        key + ' overflows the page at width ' + viewport.width)
    }
    assert.equal(documents, 1)
    assert.deepEqual(errors, [])
    console.log('PASS Chrome', viewport.width, 'px, 8 fixtures, interaction, import and export')
  } finally {
    await context.close()
  }
}

let browser
try {
  browser = await chromium.launch({channel:'chrome', headless:true})
  console.log('Chrome', browser.version())
  await exercise(browser, {width:1366, height:900})
  await exercise(browser, {width:390, height:844})
} finally {
  server.close()
  server.closeAllConnections()
  await browser?.close()
}
