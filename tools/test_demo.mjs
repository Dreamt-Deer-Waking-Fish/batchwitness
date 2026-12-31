// Exercise the actual inline MoonBit engine and state functions, without a DOM.
// The integration test never reads anything outside the local checkout.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {spawnSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {fileURLToPath} from 'node:url'
import vm from 'node:vm'

const cwd = fileURLToPath(new URL('..', import.meta.url))
const read = f => readFileSync(new URL('../' + f, import.meta.url), 'utf8').replaceAll('\r\n','\n')
const html = read('_build/batchwitness.html')
const scripts = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => m[1])
assert.equal(scripts.length,3)
assert.ok(html.includes("connect-src 'none'"))
const credits = /<pre lang="en" tabindex="0">([^<]*)<\/pre>/.exec(html)[1]
  .replaceAll('&gt;','>').replaceAll('&lt;','<').replaceAll('&amp;','&')
for (const path of ['LICENSE', 'third_party/moonbit-core/LICENSE', 'third_party/moonbit-core/NOTICE',
  'third_party/runner-images/LICENSE', 'examples/sources.json']) assert.ok(credits.includes(read(path)),path)
new vm.Script(scripts[2])
const context = vm.createContext({})
for (const program of scripts.slice(0,2)) new vm.Script(program).runInContext(context,{timeout:30000})
const lab = new vm.Script('session').runInContext(context)
const hash = createHash('sha256').update(
  read('_build/js/release/build/bridge/bridge.js').replace(
    /\b(\d+(?:\.\d+)?[eE][+-])0+(\d+)\b/g,
    (_, prefix, exponent) => prefix + String(Number(exponent))
  )
).digest('hex')
const normalized = x => JSON.parse(JSON.stringify(x))
const opening = new vm.Script('openingStory').runInContext(context)
for (const key of ['first', 'runner-day', 'wheel-broad']) {
  assert.deepEqual(normalized(opening('#en/'+key)), {key,english:true})
  assert.deepEqual(normalized(opening('#zh/'+key)), {key,english:false})
}
for (const invalid of ['', '#', 'en/first', '#en/custom', '#zh/paths', '#en/runner-full',
  '#EN/first', '#en/first/', '#en/first\n', '#zh//first', '#en/%66irst', '#en/first?key=1',
  '#en/__proto__', '#zh/constructor', '#en/'+ 'a'.repeat(100000)]) assert.equal(opening(invalid), null)
const sendCases = process.argv[2] === '--cases'
const bridge = read('_build/js/release/build/bridge/bridge.js').replace(
  /\b(\d+(?:\.\d+)?[eE][+-])0+(\d+)\b/g,
  (_, prefix, exponent) => prefix + String(Number(exponent))
)
const footer = /\bexport\s*\{[^}]+\}\s*;?\s*$/.exec(bridge)
assert.ok(footer && footer.index > 0 && scripts[0].includes(bridge.slice(0,footer.index)))
// Reconstruct the current input independently using only the public export.
function replay(s) {
  assert.equal(s.format,'batchwitness/experiment/1')
  const m = normalized(s.original)
  assert.ok(['before_to_after','after_to_before'].includes(s.orientation))
  if (s.patches) {
    assert.equal(s.mode,'simulation')
    assert.ok(['source','target'].includes(s.simulatedRole))
    assert.equal(s.patches.normalization,'unique_sorted_items_both_sides')
    for (const r of m.before.concat(m.after)) r.items = Array.from(new Set(r.items)).sort()
    assert.ok(['original_before','original_after'].includes(s.patches.side))
    const destination = s.patches.side === 'original_before' ? m.before : m.after
    for (const change of s.patches.edits) {
      const row = destination.find(r=>r.id===change.target)
      for (const x of change.add) {
        assert.ok(!row.items.includes(x))
        row.items.push(x)
      }
      row.items.sort()
    }
    const source = s.orientation === 'after_to_before' ? m.after : m.before
    assert.equal(s.simulatedRole,source === destination ? 'source':'target')
  } else {
    assert.equal(s.mode,s.fixture === 'custom'?'local':'fixture')
    assert.equal(s.simulatedRole,null)
  }
  if (s.orientation === 'after_to_before') [m.before,m.after] = [m.after,m.before]
  return m
}
let comparisons = 0
const uiBridge = new vm.Script('engine').runInContext(context)
function verify(snapshot) {
  const s = normalized(snapshot)
  assert.equal(s.engineSha256,hash)
  assert.deepEqual(s.input,replay(s))
  const raw = lab.state.raw
  assert.deepStrictEqual(JSON.parse(raw), s.input)
  const auditText = uiBridge.audit(raw)
  const impactText = uiBridge.impact(raw)
  const proc = spawnSync(process.execPath,['tools/batchwitness.mjs','-'],{
    cwd,input:raw,encoding:'utf8',timeout:30000,maxBuffer:10*1024*1024
  })
  assert.equal(proc.status,0)
  assert.equal(proc.stderr,'')
  assert.deepStrictEqual(s.report,JSON.parse(auditText))
  assert.deepStrictEqual(s.report,JSON.parse(proc.stdout))
  const counts = spawnSync(process.execPath,['tools/batchwitness.mjs','--impact','-'],{
    cwd,input:raw,encoding:'utf8',timeout:30000
  })
  assert.equal(counts.status,0)
  assert.equal(counts.stderr,'')
  assert.deepStrictEqual(JSON.parse(impactText),JSON.parse(counts.stdout))
  const stored = lab.impactSnapshot()
  assert.deepStrictEqual(normalized(stored),JSON.parse(impactText))
  stored.retained.bySize.length = 0
  assert.deepStrictEqual(normalized(lab.impactSnapshot()),JSON.parse(impactText))
  assert.equal(Object.hasOwn(s,'impact'),false)
  // Preserve raw texts for the duplicate-key-aware downstream comparator.
  if (sendCases) console.log(JSON.stringify({raw,auditText,impactText,audit:proc.stdout,impact:counts.stdout}))
  const expected = [s.input.before,s.input.after].map(rows => rows
    .filter(r => s.selection.request.every(name => r.items.includes(name))).map(r=>r.id).sort())
  assert.deepEqual(s.selection.matches,s.selection.request.length ? expected : null)
  const altered = lab.snapshot(s.selection.request)
  altered.input.before.length = 0
  altered.original.after.length = 0
  altered.report.relation = 'edited'
  if (altered.patches) altered.patches.edits.length = 0
  assert.deepEqual(normalized(lab.snapshot(s.selection.request)),s)
  comparisons++
}

for (const key of lab.keys) {
  const original = JSON.parse(read('examples/'+key+'.json'))
  for (const reverse of [false,true]) {
    lab.choose(key)
    if (reverse) lab.reverse()
    const state = lab.state
    const selected = state.report.lost?.request || state.report.gained?.request || []
    const obj = lab.snapshot(selected)
    verify(obj)
    assert.deepEqual(normalized(obj.original),original)
    if (obj.report.lost) {
      lab.apply()
      const copy = lab.snapshot(selected)
      verify(copy)
      assert.equal(copy.mode,'simulation')
      assert.equal(copy.patches.side,reverse?'original_before':'original_after')
      assert.equal(copy.report.lost,null)
      assert.equal(copy.report.restoration.additions,0)
      assert.deepEqual(normalized(copy.original),original)
      assert.throws(()=>lab.apply())
      lab.reverse()
      verify(lab.snapshot(selected))
      assert.deepEqual(normalized(lab.snapshot([]).original),original)
    }
    lab.reset()
    assert.deepEqual(normalized(lab.state.input),original)
    assert.equal(lab.state.reversed,false)
    assert.equal(lab.state.patches,null)
  }
}
lab.choose('first')
const names = lab.state.names
assert.equal(lab.match([]),null)
const pair = ['cmake', 'g++']
const baseline = normalized(lab.snapshot(pair))
assert.deepEqual(baseline.selection.matches, [['old'], ['y']])
// Exercise the compiled JS ABI directly, including the difference between one
// invalid element and two legal names. The textual probe remains compatible.
const summary = JSON.parse(uiBridge.impact(lab.state.raw))
assert.equal(summary.format, 'batchwitness/impact/1')
assert.deepEqual(summary.full.lost, baseline.report.lost)
assert.deepEqual(summary.full, summary.retained)
assert.deepEqual(summary.full.totals, {kept:'6', lost:'1', gained:'0'})
assert.equal(summary.full.bySize[2].lost, '1')
assert.deepEqual(JSON.parse(uiBridge.impact('{')), {
  format:'batchwitness/impact/1', status:'invalid', code:'invalid_json'
})
assert.deepEqual(JSON.parse(uiBridge.audit(lab.state.raw)), baseline.report)
const [fraction, atSize, makeSession] = new vm.Script('[fraction, sizeSummary, makeSession]').runInContext(context)
for (const [x,y,z] of [['0','0',null],['0','1','0%'],['1','1','100%'],['1','3','≈33.33%'],
  ['1','8','12.5%'],['1','10000','0.01%'],['1','6666550','<0.01%'],
  ['9999','10000','99.99%'], ['9999999999999999999999999999999999','10000000000000000000000000000000000','>99.99%']]) {
  assert.equal(fraction(x,y),z)
}
for (const k of [0,9,NaN,true,1.5,'1']) assert.throws(()=>atSize(summary.full,k),/invalid_size/)
for (const [n,d] of [[2,1],[-1,2],[0,-1],[1,0]]) assert.throws(()=>fraction(n,d),/invalid_fraction/)
assert.equal(fraction(3,20000),'≈0.02%')
const fixtures = Object.fromEntries(lab.keys.map(k => [k, JSON.parse(read('examples/'+k+'.json'))]))
const calls = []
let fault
const checked = makeSession({...uiBridge,
  audit(text) {
    calls.push(['audit',text])
    const r = JSON.parse(uiBridge.audit(text))
    if (fault === 'witness') r.lost = null
    if (fault === 'plan') r.restoration = null
    if (fault === 'cost') r.restoration.additions = 7
    return JSON.stringify(r)
  },
  impact(text) {
    calls.push(['impact',text])
    const r = JSON.parse(uiBridge.impact(text))
    if (fault === 'type') r.full.totals.kept = Number(r.full.totals.kept)
    return JSON.stringify(r)
  }
},fixtures,hash)
const sameInput = '  ' + JSON.stringify(fixtures.first) + '\n'
checked.choose('custom',sameInput)
assert.deepEqual(calls.slice(-2),[['audit',sameInput],['impact',sameInput]])
const unchanged = checked.state
assert.throws(()=>{ checked.keys.push('other') })
assert.throws(()=>{ checked.labels.first[0] = 'edited' })
assert.throws(()=>{ checked.state.input.before[0].items.length = 0 })
assert.throws(()=>{ checked.state.impact.full.totals.lost = '9' })
assert.throws(()=>{ atSize(checked.state.impact.full,3).s.lost = '9' })
assert.throws(()=>{ checked.state.report.restoration.additions = 0 })
for (let k = 1; k <= 8; k++) atSize(checked.state.impact.full,k)
checked.match(pair)
checked.snapshot(pair)
checked.impactSnapshot()
assert.equal(calls.length,4)
fault = 'type'
assert.throws(()=>checked.apply(),/impact_contract/)
assert.equal(checked.state,unchanged)
fault = 'witness'
assert.throws(()=>checked.choose('first'),/impact_disagreement/)
assert.equal(checked.state,unchanged)
for (fault of ['plan', 'cost']) {
  assert.throws(()=>checked.choose('first'),/audit_contract/)
  assert.equal(checked.state,unchanged)
}
fault = undefined
checked.choose('runner-day')
const retained = atSize(checked.state.impact.retained,2)
assert.equal(retained.old,'6792')
assert.equal(retained.s.lost,'29')
assert.equal(retained.lostShare,'≈0.43%')
checked.choose('wheel-broad')
const rare = atSize(checked.state.impact.full,3)
assert.equal(rare.s.possible,'6666891')
assert.equal(rare.s.gained,'1')
assert.equal(rare.gainedShare,'<0.01%')
assert.deepEqual(JSON.parse(uiBridge.probeItems(lab.state.raw, pair)), baseline.selection.matches)
assert.deepEqual(JSON.parse(uiBridge.probe(lab.state.raw, 'cmake g++')), baseline.selection.matches)
for (const x of [['cmake g++'], [], Array(4097).fill('cmake'), ['a'.repeat(129)]]) {
  assert.equal(uiBridge.probeItems(lab.state.raw, x), 'null')
}
assert.deepEqual(normalized(lab.snapshot([]).selection), {request:[], matches:null})
const disguised = ['cmake g++']
disguised[Symbol.iterator] = () => [][Symbol.iterator]()
assert.throws(() => lab.snapshot(disguised), /invalid_query/)
let reads = 0
const changing = [null, 'g++']
Object.defineProperty(changing, 0, {get() { return reads++ === 0 ? 'cmake' : 'cmake g++' }})
assert.deepEqual(normalized(lab.snapshot(changing)), baseline)
assert.equal(reads, 1)
const copyPair = pair.slice()
const saved = lab.snapshot(copyPair)
copyPair[0] = 'other'
assert.deepEqual(normalized(saved), baseline)
saved.selection.request[0] = 'edited'
saved.selection.matches[0].length = 0
assert.deepEqual(normalized(lab.snapshot(pair)), baseline)
assert.deepEqual(normalized(lab.match(Array(4096).fill('cmake'))), [['old'],['x','y']])
assert.deepEqual(normalized(lab.match(Array(4096).fill('x'.repeat(128)))), [[],[]])
for (const bad of [['cmake g++'], [''], ['x\ny'], ['x\ty'], ['x\r'], ['é'], ['\0'], ['\x7f'],
  [42], [null], Array(1), ['a'.repeat(129)], Array(4097).fill('x'), null, 'cmake']) {
  assert.throws(() => lab.match(bad), /invalid_query/)
  assert.throws(() => lab.snapshot(bad), /invalid_query/)
}
assert.deepEqual(normalized(lab.snapshot(pair)), baseline)
assert.deepEqual(normalized(lab.match(['cmake','cmake','g++'])), baseline.selection.matches)
assert.deepEqual(normalized(lab.match(['a'.repeat(128)])), [[],[]])
for (let mask=1; mask<=7; mask++) {
  const request = names.filter((x,i)=>mask&(1<<i))
  const [left,right] = lab.match(request)
  assert.equal(left.length,1)
  assert.equal(right.length,3-request.length)
}
const m = normalized(lab.state.original)
const special = '</script><b>x</b>'
m.before = [{id:'a',items:[special,special]},{id:'b',items:['%20','a+b']}]
m.after = [{id:'none',items:[]}]
lab.choose('custom',JSON.stringify(m))
verify(lab.snapshot([special]))
assert.equal(lab.state.report.restoration.additions,3)
lab.apply()
verify(lab.snapshot(['a+b']))
assert.equal(lab.state.original.before[0].items.length,2)
assert.throws(()=>lab.choose('custom','{}'))
assert.throws(()=>lab.choose('custom','{"a":1,"a":2}'))
assert.equal(lab.state.key,'custom')
assert.equal(lab.state.report.lost,null)
lab.choose('custom',JSON.stringify({...m,after:[]}))
assert.equal(lab.state.report.restoration.status,'no_destination')
assert.throws(()=>lab.apply())
lab.choose('custom',JSON.stringify({...m,after:[{id:'z',items:Array.from({length:4096},(_,i)=>String(i))}]}))
assert.equal(lab.state.report.restoration.fitsLimits,false)
assert.throws(()=>lab.apply())
// Reject the 4,097th cell before a copy can become a new source.
lab.reverse()
const blocked = normalized(lab.snapshot(['0']))
assert.equal(blocked.patches,null)
assert.equal(blocked.simulatedRole,null)
assert.equal(blocked.input.before[0].items.length,4096)
assert.deepEqual(blocked.input,replay(blocked))
assert.deepEqual(blocked.selection.matches,[['z'],[]])
lab.reverse()
assert.equal(lab.state.report.restoration.fitsLimits,false)
assert.throws(()=>lab.choose('custom',JSON.stringify({...m,before:[{id:'x',items:Array(4097).fill('x')}]})))
assert.equal(lab.state.input.after[0].items.length,4096)
lab.choose('custom',JSON.stringify({...m,before:[],after:[]}))
verify(lab.snapshot([]))
lab.choose('custom',JSON.stringify({...m,before:[{id:'origin',items:['c']}],
  after:[{id:'x',items:['a','a']},{id:'y',items:['b']}]}))
lab.reverse()
assert.equal(lab.state.report.restoration.additions,2)
verify(lab.snapshot(['a','b']))
lab.apply()
assert.equal(lab.state.report.restoration.additions,0)
verify(lab.snapshot(['a','b']))
assert.equal(lab.state.report.relation,'expanded')
lab.reverse()
const flipped = lab.snapshot(['a','b'])
assert.equal(flipped.simulatedRole,'source')
const wrong = normalized(flipped)
wrong.patches.side = 'original_after'
assert.throws(()=>replay(wrong))
assert.equal(flipped.report.relation,'reduced')
assert.equal(flipped.report.restoration.additions,2)
assert.throws(()=>lab.choose('custom',JSON.stringify(flipped)),/unknown_format|structure_limit|invalid_envelope/)
for (const v of [true,1,'1',null]) {
  assert.throws(()=>lab.choose('custom',JSON.stringify({...flipped.input,metadata:v})))
  assert.throws(()=>lab.choose('custom',JSON.stringify({...flipped.input,domain:v === '1' ? {} : v})))
}
const incomplete = normalized(flipped)
delete incomplete.report
assert.throws(()=>lab.choose('custom',JSON.stringify(incomplete)))
assert.throws(()=>lab.choose('custom',JSON.stringify(flipped.input).replace('"id":','"id":"dup","id":')))
verify(flipped)
lab.reset()
assert.equal(lab.state.report.relation,'incomparable')
assert.equal(lab.state.report.restoration.additions,1)
verify(lab.snapshot(['a','b']))
lab.choose('custom',JSON.stringify({...m,before:[{id:'x',items:['a','b']},
  {id:'y',items:['b','c']}],after:[{id:'dest',items:['a','c']}]}))
assert.equal(lab.state.report.restoration.additions,1)
lab.apply()
assert.deepEqual(normalized(lab.state.patches.edits),[{target:'dest',add:['b']}])
verify(lab.snapshot(['a','b','c']))
lab.reverse()
assert.deepEqual(normalized(lab.state.report.lost.request),['a','c'])
verify(lab.snapshot(['a','c']))
lab.reset()
assert.deepEqual(lab.state.reversed,false)
assert.deepEqual(lab.state.patches,null)
assert.equal(comparisons,47)
const log = sendCases ? console.error : console.log
log('Verified',comparisons,'inline audit + impact pairs against the CLI, 7 input subsets, resets and invalid inputs')
