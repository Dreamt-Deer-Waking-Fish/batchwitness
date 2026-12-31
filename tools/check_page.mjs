// Exercise the exact HTML staged for Pages. No project dependencies or public server.
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { mkdtemp, readFile, rmdir, unlink, writeFile } from 'node:fs/promises'
import { createServer } from 'node:http'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const [runtime, file, screens] = process.argv.slice(2)
assert(runtime && file, 'Pass the playwright-core directory and the generated HTML file')
const { chromium } = createRequire(import.meta.url)(resolve(runtime))
const html = await readFile(file)
const server = createServer((request, response) => {
  if (request.method !== 'GET' || !['/batchwitness/', '/batchwitness/?entry=test'].includes(request.url)) {
    response.writeHead(404).end()
    return
  }
  response.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' })
  response.end(html)
})
server.listen(0, '127.0.0.1')
await once(server, 'listening')
const url = 'http://127.0.0.1:' + server.address().port + '/batchwitness/'
// Reference values from the independent example checks, in menu order.
const fixtures = [
  ['first', '有失效', 'Reduced', '+1'],
  ['runner-focus', '有失效', 'Reduced', '+1'],
  ['runner-full', '有增有减', 'Both', '+14'],
  ['runner-day', '有增有减', 'Both', '+42'],
  ['wheel-focus', '有新增', 'Expanded', '+0'],
  ['wheel-exact', '有增有减', 'Both', '+1'],
  ['wheel-broad', '有新增', 'Expanded', '+0'],
  ['paths', '有失效', 'Reduced', '+1']
]
const expected = ['cmake', 'g++', 'gradle']

async function openOnly(context, address, fragment = '') {
  const errors = []
  let documents = 0
  let routed = false
  const page = await context.newPage()
  page.setDefaultTimeout(10000)
  page.on('pageerror', e => errors.push(e.message))
  page.on('console', m => { if (m.type() === 'error') errors.push(m.text()) })
  if (fragment) page.on('download', () => errors.push('Unexpected download'))
  const expectedDocument = r => r.url() === address && r.resourceType() === 'document'
  context.on('request', request => {
    if (expectedDocument(request)) documents++
    else errors.push('Unexpected request ' + request.url().slice(0, 120))
  })
  await context.route('**/*', async route => {
    const request = route.request()
    if (!routed && expectedDocument(request)) {
      routed = true
      return route.continue()
    }
    errors.push('Unexpected request ' + request.url().slice(0, 120))
    return route.abort()
  })
  const response = await page.goto(address + fragment)
  assert.equal(page.url(), address + fragment)
  assert.equal(response.status(), 200)
  assert.deepEqual(await response.body(), html)
  assert.deepEqual(errors, [])
  return {page, check:() => {
    assert.equal(documents, 1)
    assert.deepEqual(errors, [])
  }}
}

async function exercise(browser, viewport, address = url) {
  const offline = address.startsWith('file:')
  const context = await browser.newContext({
    viewport, offline, locale:'en-US', acceptDownloads:true, serviceWorkers:'block'
  })
  try {
    const {page, check} = await openOnly(context, address)
    const at = id => page.locator('#' + id)
    const text = id => at(id).innerText()
    const press = id => at(id).click()
    const capture = async key => {
      if (screens) await page.screenshot({path:join(screens,key+'-'+viewport.width+'.png'),animations:'disabled'})
    }
    const downloadCounts = async filename => {
      const save = page.waitForEvent('download')
      await press('saveImpact')
      const saved = await save
      assert.equal(saved.suggestedFilename(), 'batchwitness-'+filename+'-impact.json')
      const r = JSON.parse(await readFile(await saved.path(), 'utf8'))
      assert.equal(r.format, 'batchwitness/impact/1')
      assert.equal(r.status,'ok')
      return r
    }
    const fits = async label => {
      const wide = await page.evaluate(() => {
        const nodes = document.querySelectorAll('html,.stat,.ledger,.movement,.segmented,.scopeSwitch,#sizes,#totalValues dd,#query,.intro,#quickProof,.mini,.mini button,.mini th,.mini td span,.jump,.jump small,.proofTop,#notice')
        return [...nodes].filter(n=>n.scrollWidth>n.clientWidth+1).map(n=>n.id||n.className||n.tagName)
      })
      assert.deepEqual(wide, [], label+' horizontal overflow at '+viewport.width+': '+wide.join(','))
    }
    const atSize = k => page.locator('#sizes button').nth(k - 1)
    const count = async id => (await text(id)).replaceAll(',','').trim()
    check()
    assert.equal(await page.locator('html').getAttribute('lang'), 'zh-CN')
    assert.equal(await at('case').inputValue(), 'first')
    assert.equal(await text('relation'), '有失效')
    assert.equal(await text('edits'), '+1')
    await capture('first')
    await fits('first')
    await press('credits')
    const credits = page.locator('#licenses pre')
    assert.equal(await credits.isVisible(), true)
    const licenses = await credits.innerText()
    for (const name of ['Dreamt-Deer-Waking-Fish','International Digital Economy Academy',
      'Apache License','actions/runner-images','PrefectHQ/prefect','moby/moby','path_blob_sha256']) {
      assert(licenses.includes(name), name)
    }
    await fits('notices')
    await press('credits')
    await page.evaluate(()=>window.scrollTo(0,0))
    const quick = name => page.locator('#quickProof button[title="'+name+'"]')
    const mini = page.locator('#quickProof .mini')
    const checkCells = async (reversed=false, simulated=false) => {
      const columns = reversed ? ['x','y','z','old'] : ['old','x','y','z']
      assert.deepEqual(await mini.locator('thead tr:last-child th').allTextContents(),columns)
      assert.deepEqual(await mini.locator('.rowGroup').evaluateAll(ths=>ths.map(th=>th.colSpan)),reversed ? [3,1] : [1,3])
      assert(await mini.evaluate(table => {
        const groups = table.querySelectorAll('th[scope=colgroup]')
        const ids = table.tHead.rows[1].cells
        let start = 0
        return [...groups].every(group => {
          const rect = group.getBoundingClientRect()
          const first = ids[start].getBoundingClientRect()
          start += group.colSpan
          const last = ids[start-1].getBoundingClientRect()
          return Math.abs(rect.left-first.left) <= 1 && Math.abs(rect.right-last.right) <= 1
        })
      }), 'source and target must align with the rows below them')
      const absent = {x:'g++',y:'gradle',z:'cmake'}
      const facts = await mini.locator('tbody tr').evaluateAll(trs=>trs.map(tr=>[
        tr.querySelector('button').title,...Array.from(tr.cells).slice(1).map(td=>td.querySelector('span').textContent)
      ]))
      assert.deepEqual(facts,expected.map(name=>[name,...columns.map(id=>
        absent[id] !== name ? '✓' : simulated && id === 'x' ? '+' : '−')]))
      assert.equal(await mini.locator('td.simulated').count(),Number(simulated))
      const detailed = simulated && await quick('g++').getAttribute('aria-pressed') === 'true'
      assert.equal(await page.locator('#matrix td.simulated').count(),Number(detailed))
      if (simulated) {
        assert.equal(await mini.getByRole('cell',{name:'模拟补入'}).count(),1)
        assert.equal(await mini.locator('td.simulated').getAttribute('title'),'模拟补入')
      }
    }
    await checkCells()
    assert.equal(await page.locator('#quickProof .match').innerText(),'old')
    assert.equal(await mini.getByRole('cell',{name:'缺'}).count(),3)
    assert.equal(await mini.getByRole('button',{name:'g++',exact:true}).count(),1)
    await press('flip')
    await checkCells(true)
    assert.deepEqual(await mini.locator('.match').allTextContents(),['old'])
    assert.match(await text('quickProof'),/目标行 old/)
    await fits('reverse')
    await press('reset')
    for (const [token, row] of [['g++','x'],['gradle','y'],['cmake','z']]) {
      await quick(token).focus()
      const focused = await quick(token).elementHandle()
      await page.keyboard.press('Enter')
      assert(await focused.evaluate(b=>b.isConnected && b===document.activeElement))
      assert.equal(await quick(token).getAttribute('aria-pressed'),'false')
      assert.equal(await mini.locator('.omitted button').getAttribute('title'),token)
      assert((await text('quickProof')).includes('目标行 '+row))
      await checkCells()
      assert.equal(await atSize(2).getAttribute('aria-pressed'),'true')
      assert.equal(await count('lostCount'),'0')
      assert.deepEqual(await page.locator('#quickProof .match').allTextContents(),['old',row])
      assert.equal(await text('edits'),'+1')
      assert.equal(await text('relation'),'有失效')
      await page.keyboard.press('Space')
      assert(await focused.evaluate(b=>b.isConnected && b===document.activeElement))
      await focused.dispose()
      assert.equal(await atSize(3).getAttribute('aria-pressed'),'true')
      assert.equal(await mini.locator('.omitted').count(),0)
    }
    assert.match(await text('selectedKind'),/自由选择/)
    for (const token of expected) await quick(token).click()
    assert.match(await text('quickProof'),/先选一件/)
    assert.equal(await mini.locator('.omitted').count(),3)
    assert.equal(await mini.locator('.match').count(),0)
    assert.equal(await atSize(1).getAttribute('aria-pressed'),'true')
    await checkCells()
    await press('reset')
    assert.equal(await atSize(3).getAttribute('aria-pressed'),'true')
    assert.equal(await count('lostCount'),'1')
    assert.equal(await count('toCount'),'0')
    assert.equal(await at('showGained').isDisabled(),true)
    await atSize(3).press('ArrowLeft')
    assert.equal(await count('keptCount'),'3')
    assert.equal(await count('possible'),'3')
    assert.match(await text('selectedKind'),/最短失效.*3 项/)
    assert.equal(await at('showLost').isDisabled(),true)
    assert.equal(await page.locator('#selected [aria-pressed=true]').count(),3)
    await atSize(2).press('End')
    assert.equal(await count('possible'),'0')
    await atSize(3).click()
    assert.deepEqual(await page.locator('#witness .wit:first-child code').allTextContents(), expected)
    assert.equal(await page.locator('#matrix tbody tr .result.yes').count(), 1)
    const chip = page.locator('#selected button[title="g++"]')
    await chip.click()
    assert.match(await text('answer'), /目标\s+x/)
    assert.equal(await mini.locator('.omitted button').getAttribute('title'),'g++')
    assert.deepEqual(await mini.locator('.match').allTextContents(),['old','x'])
    assert.equal(await text('relation'), '有失效')
    await chip.click()
    assert.match(await text('answer'), /目标\s+无/)
    await press('apply')
    await checkCells(false,true)
    assert.match(await text('selectedKind'),/复查/)
    assert.deepEqual(await mini.locator('.match').allTextContents(),['old','x'])
    await quick('g++').click()
    await checkCells(false,true)
    assert.equal(await mini.locator('.omitted td.simulated').count(),1)
    await quick('g++').click()
    assert.match(await text('selectedKind'),/自由选择/)
    assert.equal(await text('edits'), '+0')
    assert.match(await text('answer'), /目标\s+x/)
    await press('flip')
    await checkCells(true,true)
    assert.deepEqual(await mini.locator('.match').allTextContents(),['x','old'])
    assert.match(await text('quickProof'),/目标行 old/)
    assert.equal(await at('notice').isVisible(), true)
    await press('open')
    await at('manifest').fill('{')
    await press('review')
    await press('close')
    assert.match(await text('notice'),/已取消导入/)
    await press('acknowledge')
    assert.doesNotMatch(await text('notice'),/已取消导入/)
    assert.match(await text('notice'),/反向比较.*模拟中/)
    await fits('reverse simulation')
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
    const sim = await downloadCounts('first-simulation-reverse')
    assert.equal(sim.full.lost,null)
    assert.equal(sim.full.gained,null)
    assert(!data.original.after.find(row => row.id === 'x').items.includes('g++'))
    await press('reset')
    await checkCells()
    assert.equal(await at('notice').isVisible(), false)
    assert.equal(await text('edits'), '+1')
    await press('open')
    await at('manifest').fill('{')
    await press('review')
    assert.match(await text('invalid'), /输入未通过/)
    assert(await at('editor').evaluate(el => el.scrollWidth <= el.clientWidth+1))
    await press('close')
    assert.equal(await at('case').inputValue(), 'first')
    assert.match(await text('notice'), /上一次成功/)
    const savedFirst = await downloadCounts('first')
    assert.equal(savedFirst.full.totals.lost,'1')
    assert.equal(await at('notice').isVisible(),false)
    await press('language')
    assert.equal(await text('relation'), 'Reduced')
    assert.deepEqual(await mini.locator('.rowGroup').allTextContents(),['Source','Target'])
    await checkCells()
    assert.equal(await mini.getByRole('cell',{name:'Missing'}).count(),3)
    await fits('first English')
    await press('open')
    const valid = await at('manifest').inputValue()
    await at('manifest').fill('{')
    await press('review')
    assert.match(await text('invalid'), /Input unchanged/)
    assert.equal(await at('editor').isVisible(), true)
    assert(await at('editor').evaluate(el => el.scrollWidth <= el.clientWidth+1))
    await page.keyboard.press('Escape')
    await at('editor').waitFor({state:'hidden'})
    assert.match(await text('notice'),/Import cancelled/)
    await press('acknowledge')
    assert.equal(await at('notice').isVisible(),false)
    await press('open')
    assert.equal(await at('manifest').inputValue(),valid)
    const changed = JSON.parse(valid)
    changed.after.find(row => row.id === 'x').items.push('g++')
    await at('manifest').fill(JSON.stringify(changed))
    await press('review')
    assert.equal(await at('editor').isVisible(), false)
    assert.equal(await at('case').inputValue(), 'custom')
    assert.equal(await text('relation'), 'Equivalent')
    assert.equal(await text('edits'), '+0')
    await press('open')
    const token = 'a'.repeat(128)
    await at('manifest').fill(JSON.stringify({...changed,before:[{id:'a',items:[token]}],after:[]}))
    await press('review')
    assert.equal(await page.locator('#quickProof .jump b').textContent(),token)
    await fits('long custom identifier')
    await page.locator('#quickProof .jump').click()
    assert(await at('query').evaluate(q=>q===document.activeElement))
    await press('runnerCase')
    assert.equal(await at('case').inputValue(), 'runner-day')
    assert.equal(await at('onlyShared').getAttribute('aria-pressed'),'true')
    assert.equal(await atSize(2).getAttribute('aria-pressed'),'true')
    assert.equal(await count('fromCount'),'6792')
    assert.equal(await count('keptCount'),'6763')
    assert.equal(await count('lostCount'),'29')
    assert.equal(await count('neitherCount'),'3219')
    assert.match(await text('lostSub'), /≈0.43%/)
    const runner = await downloadCounts('runner-day')
    assert.equal(runner.full.bySize[1].lost,'2197')
    assert.equal(runner.retained.bySize[1].lost,'29')
    assert.equal(runner.retained.names,142)
    assert.equal(runner.full.names,176)
    const jump = page.locator('#quickProof .jump')
    assert.match(await jump.innerText(),/Ansible 2\.21\.6 \+ Ant 1\.10\.15/)
    await jump.click()
    assert(await at('query').evaluate(q=>q===document.activeElement))
    const selectedTitles = () => page.locator('#selected [aria-pressed=true]').evaluateAll(xs=>xs.map(x=>x.title))
    const pair = ['Ansible%202.21.6','Ant%201.10.15']
    assert.deepEqual(await selectedTitles(),pair)
    assert.equal(await text('edits'),'+42')
    await press('fullSet')
    assert.deepEqual(await selectedTitles(),pair)
    assert.equal(await count('lostCount'),'2197')
    assert.match(await text('selectedKind'),/Shared names.*Shortest loss/)
    assert.equal(await text('edits'),'+42')
    await press('onlyShared')
    await press('clear')
    assert.equal(await jump.count(),0)
    assert.match(await text('quickProof'),/Choose a request/)
    await press('showLost')
    assert.deepEqual(await selectedTitles(),pair)
    assert.equal(await page.locator('#matrix tbody tr .result.yes').count() > 0,true)
    await press('backSize')
    assert.equal(await atSize(2).evaluate(b=>b === document.activeElement), true)
    await press('flip')
    assert.equal(await count('gainedCount'),'29')
    await press('wheelCase')
    assert.equal(await count('possible'),'6666891')
    assert.equal(await count('gainedCount'),'1')
    assert.match(await text('gainedSub'),/<0.01%/)
    await press('showGained')
    assert.deepEqual(await page.locator('#selected [aria-pressed=true]').evaluateAll(xs=>xs.map(x=>x.title)),
      ['pywin32','pyyaml-ft','ray'])
    assert.match(await text('answer'),/W13/)
    const wheel = await downloadCounts('wheel-broad')
    assert.equal(wheel.full.bySize[2].gained,'1')
    assert.deepEqual(wheel.retained,wheel.full)
    await press('totalTitle')
    assert.deepEqual(await page.locator('#totalValues dd').allTextContents(),
      ['kept','lost','gained'].map(k=>wheel.full.totals[k]))
    await fits('totals')
    await atSize(8).click()
    await fits('size eight')
    await press('open')
    const large = {...changed,before:[{id:'a',items:Array.from({length:4096},(_,i)=>String(i))}],after:[]}
    await at('manifest').fill(JSON.stringify(large))
    await press('review')
    await press('onlyShared')
    assert.match(await text('impactNote'),/No shared names/)
    assert.equal(await count('possible'),'0')
    assert.equal(await at('showLost').isDisabled(),true)
    assert.equal(await text('relation'),'Reduced')
    await press('fullSet')
    await atSize(8).click()
    await press('totalTitle')
    assert.equal(await count('lostCount'),'1951589337580920650595840')
    assert.equal((await page.locator('#totalValues dd').allTextContents())[1],String((1n<<4096n)-1n))
    await fits('large counts')
    await at('case').selectOption('first')
    for (const language of ['en', 'zh-CN']) {
      if (language === 'zh-CN') await press('language')
      assert.equal(await page.locator('html').getAttribute('lang'), language)
      assert.deepEqual(await page.locator('#case option').evaluateAll(opts => opts.map(o => o.value)),
        fixtures.map(row => row[0]))
      for (const [key, zh, en, edits] of fixtures) {
        await at('case').selectOption(key)
        assert.equal(await at('case').inputValue(), key)
        assert.equal(await at('notice').isVisible(), false)
        assert.equal(await text('relation'), language === 'en' ? en : zh, key)
        assert.equal(await text('edits'), edits, key)
        assert((await text('scopeTitle')).trim())
        await fits(language + ' ' + key)
        if (screens && ['runner-day','wheel-broad'].includes(key)) {
          await page.evaluate(()=>window.scrollTo(0,0))
          await capture(key+'-'+language)
        }
      }
    }
    check()
    console.log('PASS Chrome', viewport.width, 'px, 8 fixtures in both languages, interaction, import and export',
      offline ? 'offline file' : 'loopback')
  } finally {
    await context.close()
  }
}

// Fresh documents only. Changing the fragment inside a document must never
// replace a local manifest, navigate off site or cause a download.
async function entries(browser, address) {
  const offline = address.startsWith('file:')
  const stories = [
    ['first','fullSet','1','1','0'],
    ['runner-day','onlyShared','10011','29','0'],
    ['wheel-broad','fullSet','6666891','0','1']
  ]
  const tests = ['en','zh'].flatMap(lang => stories.map(s=>['#'+lang+'/'+s[0],lang,s]))
  for (const fragment of ['#en/custom', '#EN/first', '#en/first/', '#zh/paths', '#en/custom?data=bwPrivate']) {
    tests.push([fragment,'zh',stories[0]])
  }
  for (const [fragment, lang, [fixture,scope,possible,lost,gained]] of tests) {
    const context = await browser.newContext({
      viewport:{width:390, height:844}, offline, locale:'en-US', serviceWorkers:'block'
    })
    try {
      const {page, check} = await openOnly(context, address, fragment)
      const at = id => page.locator('#'+id)
      const number = async id => (await at(id).innerText()).replaceAll(',','').trim()
      assert.equal(await page.locator('html').getAttribute('lang'), lang === 'en' ? 'en':'zh-CN', fragment)
      assert.equal(await at('case').inputValue(),fixture)
      assert.equal(await at(scope).getAttribute('aria-pressed'),'true')
      assert.equal(await number('possible'), possible)
      assert.equal(await number('lostCount'), lost)
      assert.equal(await number('gainedCount'), gained)
      assert.equal(await at('editor').isVisible(),false)
      assert(!(await page.locator('body').innerText()).includes('bwPrivate'))
      if (fragment === '#'+lang+'/'+fixture) {
        const initial = await page.evaluate(()=>history.length)
        if (fixture === 'runner-day' && lang === 'en') {
          await at('open').click()
          await at('review').click()
          assert.equal(await at('case').inputValue(),'custom')
        } else {
          const action = fixture === 'first' ? (lang === 'en' ? 'apply':'flip')
            : fixture === 'runner-day' ? 'wheelCase' : 'language'
          await at(action).click()
        }
        assert.equal(page.url(),address)
        assert.equal(await page.evaluate(()=>history.length),initial)
        if (await at('case').inputValue() === 'custom') {
          await page.goto(address+'#zh/first')
          assert.equal(await at('case').inputValue(),'custom')
          assert.equal(await page.locator('html').getAttribute('lang'),'en')
        }
      }
      check()
    } finally {
      await context.close()
    }
  }
  console.log('PASS 6 public entries and 5 fallback cases, no extra requests or downloads',
    offline ? 'offline file' : 'loopback')
}

let browser
try {
  browser = await chromium.launch({channel:'chrome', headless:true})
  console.log('Chrome', browser.version())
  await exercise(browser, {width:1366, height:900})
  await exercise(browser, {width:390, height:844})
  await exercise(browser, {width:320, height:720})
  await entries(browser, url+'?entry=test')
  await new Promise((done, fail) => {
    server.close(error => error ? fail(error) : done())
    server.closeAllConnections()
  })
  // A downloaded copy must work without an HTTP origin, sibling assets or a network.
  const folder = await mkdtemp(join(tmpdir(), 'batchwitness-page-'))
  const local = join(folder, 'BatchWitness lab.html')
  let written = false
  try {
    await writeFile(local, html, {flag:'wx'})
    written = true
    await exercise(browser, {width:1024, height:768}, pathToFileURL(local).href)
    await entries(browser, pathToFileURL(local).href)
  } finally {
    if (written) await unlink(local)
    await rmdir(folder)
  }
} finally {
  if (server.listening) {
    server.close()
    server.closeAllConnections()
  }
  await browser?.close()
}
