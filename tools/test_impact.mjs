// Exercise the opt-in CLI, including bad responses from a separate mock bridge.
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmdirSync, unlinkSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { validateImpact } from './impact_contract.mjs'
import { impact } from '../_build/js/release/build/bridge/bridge.js'

const cwd = fileURLToPath(new URL('..', import.meta.url))
const file = 'examples/first.json'
const raw = readFileSync(join(cwd, file), 'utf8')
const input = JSON.parse(raw)
const mode = '--impact', gate = '--fail-on-loss'
const format = 'batchwitness/impact/1'
let calls = 0, mutations = 0
function check(args, data, status, code, base = cwd, tag = format) {
  const run = spawnSync(process.execPath, ['tools/batchwitness.mjs', ...args], {
    cwd:base, input:data, encoding:'utf8', timeout:60000
  })
  if (run.error) throw run.error
  assert.equal(run.status, status, JSON.stringify(args) + run.stderr + run.stdout.slice(0, 160))
  assert.equal(run.stderr, '')
  const parsed = JSON.parse(run.stdout)
  assert.equal(parsed.format, tag)
  if (code) assert.deepEqual(parsed, {format:tag, status:status === 2 ? 'invalid' : 'internal', code})
  else assert.equal(parsed.status, 'ok')
  calls++
  return run.stdout
}

const original = check([mode, file], '', 0)
assert.deepEqual(JSON.parse(original), JSON.parse(impact(raw)))
for (const args of [[mode, gate, '-'], [gate, mode, '-'], [gate, mode, '--', file]]) {
  assert.equal(check(args, raw, 1), original)
}
assert.equal(check([mode, '-'], raw.padEnd(3145728, ' '), 0), original)
check([mode, '-'], raw.padEnd(3145729, ' '), 2, 'wire_limit')
check([mode, gate, '-'], Buffer.from([255]), 2, 'non_ascii')
check([mode, '--', '--absent'], '', 2, 'read_error')
check([gate, mode, '-'], '{"a":0,"a":1}', 2, 'invalid_json')
for (const args of [[mode], [mode, mode, '-'], [gate, mode, gate, file], [file, mode],
  ['--bad', mode, file], ['--help', mode], [mode, '--help'], [mode, ''], [mode, '--'],
  [mode, '-', 'x'], [mode, '--', '-', 'x']]) check(args, raw, 2, 'usage')
for (const args of [['--impact=1', file], ['--', file, mode], [gate, '--', file, mode]]) {
  check(args, raw, 2, 'usage', cwd, 'batchwitness/report/1')
}
check(['foo.json', mode], raw, 2, 'usage', cwd, 'batchwitness/impact/1')
for (const args of [[mode, gate, mode, file],
  [mode, '--help'], [mode, '--', file, mode]]) {
  check(args, raw, 2, 'usage', cwd, 'batchwitness/impact/1')
}
const flipped = {...input, before:input.after, after:input.before}
const gain = JSON.parse(check([gate, mode, '-'], JSON.stringify(flipped), 0))
assert.deepEqual(gain.full.gained, JSON.parse(original).full.lost)
const removed = JSON.parse(check([mode, gate, '-'], JSON.stringify({...input,after:[]}), 1))
assert.equal(removed.retained.lost, null)
assert.equal(removed.retained.names, 0)
assert.equal(removed.full.totals.lost, '7')
const empty = JSON.parse(check([mode, gate, '-'], JSON.stringify({...input,before:[],after:[]}), 0))
assert.deepEqual(empty.full, empty.retained)
assert.ok(empty.full.bySize.every(s => s.possible === '0'))

// Exercise the real CLI and validators at both exact decimal limits. All
// sixteen 4096-item rows are disjoint, including across the two sides.
const rows = Array.from({length:16}, (_,i) => ({
  id:String(i % 8), items:Array.from({length:4096}, (_,j) => String(i*4096+j))
}))
const maximum = {...input, before:rows.slice(0,8), after:rows.slice(8)}
const max = JSON.parse(check([mode, gate, '-'], JSON.stringify(maximum), 1))
assert.equal(validateImpact(max, maximum), true)
assert.equal(max.full.names,65536)
assert.equal(max.retained.names,0)
assert.equal(max.full.bySize[7].possible,'8435937701339247225663743728803840')
assert.equal(max.full.bySize[7].lost,'15612714700647365204766720')
assert.equal(max.full.bySize[7].gained,max.full.bySize[7].lost)
const expectedTotal = String(8n * ((1n << 4096n) - 1n))
assert.equal(expectedTotal.length,1234)
assert.deepEqual(max.full.totals,{kept:'0',lost:expectedTotal,gained:expectedTotal})
const gateCase = (a,b) => {
  const manifest = {...input,before:[{id:'r',items:[...a]}],after:[{id:'r',items:[...b]}]}
  const report = JSON.parse(check([mode, gate, '-'],JSON.stringify(manifest),1))
  assert.equal(report.retained.names,b.length)
  assert.equal(report.retained.lost,null)
  assert.equal(report.retained.totals.kept,String((1n<<BigInt(b.length))-1n))
  assert.equal(report.full.totals.lost,String((1n<<BigInt(new Set(a).size))-(1n<<BigInt(b.length))))
  return report
}
assert.deepEqual(gateCase('ab','a').full.lost.request,['b'])
assert.equal(gateCase('abcdefghh','abcdefg').full.names,8)
assert.equal(gateCase('abcdefghijkl','abcdefgh').full.bySize[7].lost,'494')
assert.equal(gateCase('abcdefghijkl','abcdefghij').retained.bySize[7].kept,'45')

// The other extreme has fully overlapping support, 65536 raw entries
// and exactly 1 MiB of identifiers, including both domains and all IDs.
const common = Array.from({length:4096}, (_,i) => String(i).padStart(i < 2 ? 15 : 16,'_'))
const side = Array.from({length:8}, (_,i) => ({id:String(i),items:common}))
const overlap = {...input,domain:'coverage',before:side,after:side}
assert.equal(16*common.join('').length + 2*overlap.domain.length + 16,1048576)
const packed = JSON.stringify(overlap).padEnd(3145728,' ')
assert.equal(packed.length,3145728)
const exact = JSON.parse(check([mode,gate,'-'],packed,0))
assert.deepEqual(exact.full,exact.retained)
assert.deepEqual(exact.full.totals,{kept:String((1n<<4096n)-1n),lost:'0',gained:'0'})
assert.equal(exact.full.bySize[7].kept,'1951589337580920650595840')
check([mode,'-'],JSON.stringify(overlap).replace(common[0],common[0]+'x'),2,'pair_budget')
check([mode,'-'],JSON.stringify({...input,before:[{id:'r',items:Array(4097).fill('x')}]}),2,'item_limit')
check([mode,'-'],raw.replace('cmake','x'.repeat(129)),2,'invalid_item')
check([mode,'-'],raw.replace('cmake','\\u0078'.repeat(128)+'x'),2,'structure_limit')

function corrupt(base, op) {
  const r = structuredClone(base)
  op(r)
  return r
}
function reject(base, originalInput, op) {
  const wrong = corrupt(base, op)
  assert.throws(() => validateImpact(wrong, originalInput))
  mutations++
  return wrong
}
const baseline = JSON.parse(original)
assert.equal(validateImpact(baseline, input), true)
for (const value of [1, true, null, [], '-1', '', '01', '00', '0.0', '1e0', '1 ',
  '1\n', '+1', '１', '1'.repeat(35), '1'.repeat(1235), '9'.repeat(100000)]) {
  reject(baseline, input, x => { x.full.bySize[2].lost = value })
  reject(baseline, input, x => { x.retained.totals.lost = value })
}
const malformed = [
  x => { x.internal = true }, x => { x.full.warnings = [] },
  x => { delete x.retained }, x => { x.status = 'success' }, x => { x.domain = 'else' },
  x => { x.semantics = 'constrained' }, x => { x.full.names++ },
  x => { x.full.totals.neither = '0' }, x => { x.full.totals.kept = '7' },
  x => { x.full.totals.lost = '0' }, x => { x.full.bySize.shift() },
  x => { x.full.bySize[0].size = '1' }, x => { x.full.bySize[7].size = 9 },
  x => { x.full.bySize[2].neither = '1' }, x => { x.full.bySize[2].possible = '2' },
  x => { x.full.bySize[1].lostExample = [] }, x => { x.full.bySize[2].lostExample.reverse() },
  x => { x.full.bySize[2].lostExample[2] = 'other' },
  x => { x.full.bySize[2].lostExample.pop() }, x => { x.full.bySize[2].changed = '1' },
  x => { x.full.lost = null }, x => { x.full.gained = x.full.lost },
  x => { x.full.lost.origins.push('x') }, x => { x.full.lost.rejected.pop() },
  x => { x.full.lost.rejected[0].missing = ['cmake'] },
  x => { x.full.lost.rejected[1].target = 'z' }, x => { x.full.lost.request = ['g++'] }
]
for (const op of malformed) reject(baseline, input, op)
reject(gain, flipped, x => { x.retained.gained.origins = [] })
reject(gain, flipped, x => { x.retained.bySize[2].gainedExample = null })
const mixed = {...input, before:[{id:'s',items:['a','b','d','a']}],
  after:[{id:'t',items:['a']},{id:'y',items:['b']},{id:'x',items:['c']}]}
const result = JSON.parse(impact(JSON.stringify(mixed)))
assert.equal(validateImpact(result, mixed), true)
reject(result, mixed, x => { x.retained.bySize[1].lostExample = ['a','d'] })
reject(result, mixed, x => { x.retained.lost = x.full.lost })
reject(result, mixed, x => { x.full.bySize[1].lostExample = ['a','c'] })
reject(result, mixed, x => { x.full.bySize[0].kept = '1'; x.full.bySize[0].neither = '1' })

// Falsify counts that looking at totals and displayed sizes separately misses.
function rejectCounts(before, after, mutate) {
  const rows = strings => strings.map((s, i) => ({id:String(i), items:[...s]}))
  const data = {...input, before:rows(before), after:rows(after)}
  const actual = JSON.parse(impact(JSON.stringify(data)))
  assert.equal(validateImpact(actual, data), true)
  reject(actual, data, mutate)
}
const duplicate = ['123456789','123456789']
for (const count of ['1022','512']) rejectCounts(duplicate, duplicate, r => {
  r.full.totals.kept = r.retained.totals.kept = count
})
rejectCounts(['123456789','012345678','1x'], ['12345678','23456789','012345678'], r => {
  const pair = r.full.bySize[1]
  pair.lost = String(BigInt(pair.lost) + 1n)
  pair.neither = String(BigInt(pair.neither) - 1n)
})
rejectCounts(['123456789','12345678x'], ['12345678','9'], r => {
  r.full.totals.lost = String(BigInt(r.full.totals.lost) + 1n)
})
rejectCounts(['123456789','012345678','1x'], ['12345678','23456789','01234567'], r => {
  const pair = r.full.bySize[1]
  pair.lost = String(BigInt(pair.lost) + 1n)
  pair.neither = String(BigInt(pair.neither) - 1n)
})

rejectCounts(['12345678x','012345678'], ['12345678','012345678'], r => {
  const pair = r.full.bySize[1]
  pair.lost = String(BigInt(pair.lost) + 1n)
  pair.neither = String(BigInt(pair.neither) - 1n)
})
function shiftKept(delta, pair = false) {
  return r => {
    for (const s of [r.full, r.retained]) {
      const adjust = counts => {
        counts.kept = String(BigInt(counts.kept) + delta)
        counts.lost = String(BigInt(counts.lost) - delta)
        counts.gained = String(BigInt(counts.gained) - delta)
      }
      adjust(s.totals)
      if (pair) {
        adjust(s.bySize[1])
        s.bySize[1].neither = String(BigInt(s.bySize[1].neither) + delta)
      }
    }
  }
}
rejectCounts(['012345678','012345679','a'], ['01234568a','01234569a','7'], shiftKept(1n))
rejectCounts(['123456789','012345678','a'], ['123456789','23456789a','0'], shiftKept(-1n))
rejectCounts(['ab','cd',''], ['ac','bd',''], shiftKept(1n, true))
const broad = ['123456789Bx', ...Array(4).fill('123456789Ax')]
const narrow = ['123456789A','B']
rejectCounts(broad, narrow, r => { r.full.totals.lost = String(BigInt(r.full.totals.lost) + 176n) })
rejectCounts(narrow, broad, r => { r.full.totals.gained = String(BigInt(r.full.totals.gained) + 176n) })

const sandbox = mkdtempSync(join(cwd, '_build', 'impact-checks-'))
const entry = join(sandbox, 'tools', 'batchwitness.mjs')
const contract = join(sandbox, 'tools', 'impact_contract.mjs')
const dir = join(sandbox, '_build', 'js', 'release', 'build', 'bridge')
const bridge = join(dir, 'bridge.js')
mkdirSync(join(sandbox, 'tools'))
mkdirSync(dir, {recursive:true})
const mock = r => writeFileSync(bridge,
  'export const wireBudget=()=>3145728; export const impact=()=>' + JSON.stringify(JSON.stringify(r)))
try {
  copyFileSync(join(cwd, 'tools', 'batchwitness.mjs'), entry)
  check([mode, '-'], raw, 3, 'build_required', sandbox)
  mock(baseline)
  check([mode, '-'], raw, 3, 'engine_error', sandbox)
  copyFileSync(join(cwd, 'tools', 'impact_contract.mjs'), contract)
  unlinkSync(bridge)
  check([mode, '-'], raw, 3, 'build_required', sandbox)
  writeFileSync(bridge, "import './missing-dependency.mjs'")
  check([mode, '-'], raw, 3, 'engine_error', sandbox)
  writeFileSync(bridge, 'export const wireBudget=()=>3145728; export const audit=x=>x')
  check([mode, '-'], raw, 3, 'engine_error', sandbox)
  mock(baseline)
  for (const path of ['-',mode,gate,'--help','--']) {
    const name = join(sandbox, path)
    writeFileSync(name, raw)
    try {
      assert.equal(check([mode, gate, '--', path], 'not the file', 1, undefined, sandbox), original)
    } finally { unlinkSync(name) }
  }
  mock({format, status:'internal', code:'impact_disagreement'})
  check([mode, gate, '-'], raw, 3, 'impact_disagreement', sandbox)
  mock({format, status:'invalid', code:'invalid_item'})
  check([mode, '-'], raw, 2, 'invalid_item', sandbox)
  for (const wrong of [null, {format, status:'internal', code:'report_disagreement'},
    {format, status:'internal', code:'impact_disagreement', extra:1},
    {...baseline, format:'batchwitness/report/1'},
    {format, status:'invalid', code:'usage'}, {format, status:'invalid', code:'invalid_item', message:raw},
    corrupt(baseline, x => { x.full.lost = null }), corrupt(baseline, x => { x.full.totals.gained = '-1' })]) {
    mock(wrong)
    check([mode, gate, '-'], raw, 3, 'engine_error', sandbox)
  }
} finally {
  for (const f of [entry, contract, bridge]) {
    try { unlinkSync(f) } catch (e) { if (e.code !== 'ENOENT') throw e }
  }
  for (const d of ['tools','_build/js/release/build/bridge','_build/js/release/build',
    '_build/js/release','_build/js','_build','.']) rmdirSync(join(sandbox, d))
}
console.log('Verified', calls, 'impact CLI cases and rejected', mutations, 'mutated reports')
