import assert from 'node:assert/strict'
import { spawn, spawnSync } from 'node:child_process'
import { readFileSync, mkdirSync, mkdtempSync, copyFileSync, writeFileSync, unlinkSync, rmdirSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const cwd = fileURLToPath(new URL('..', import.meta.url))
const sample = readFileSync(new URL('../examples/first.json', import.meta.url), 'utf8')
let cases = 0

function check(args, input, expected, code, base = cwd) {
  const proc = spawnSync(process.execPath, ['tools/batchwitness.mjs', ...args], {
    cwd: base, input, encoding: 'utf8', timeout: 30000, maxBuffer: 8 * 1024 * 1024
  })
  if (proc.error) throw proc.error
  assert.equal(proc.status, expected, proc.stderr + proc.stdout.slice(0, 200))
  assert.equal(proc.stderr, '')
  const result = JSON.parse(proc.stdout)
  assert.equal(result.format, 'batchwitness/report/1')
  assert.equal(result.status, expected === 3 ? 'internal' : expected === 2 ? 'invalid' : 'ok')
  if (code) {
    assert.equal(result.code, code)
    assert.deepEqual(Object.keys(result).sort(), ['code', 'format', 'status'])
  } else {
    assert.equal(result.witnessesVerified, true)
    assert.equal(result.placementChecked, true)
  }
  cases++
  return result
}

const file = check(['examples/first.json'], '', 0)
assert.deepEqual(check(['--fail-on-loss', '-'], sample, 1), file)
assert.deepEqual(file.lost.request, ['cmake', 'g++', 'gradle'])
assert.deepEqual(file.lost.rejected.map(item => item.missing), [['g++'], ['gradle'], ['cmake']])
assert.equal(file.restoration.additions, 1)
assert.equal(file.restoration.fitsLimits, true)

const m = JSON.parse(sample)
const flipped = { ...m, after: m.before, before: m.after }
assert.deepEqual(check(['--fail-on-loss', '-'], JSON.stringify(flipped), 0).gained, file.lost)
assert.equal(check(['--fail-on-loss', '-'], JSON.stringify({ ...m, after: m.before }), 0).relation, 'equivalent')
assert.equal(check(['--fail-on-loss', '-'], JSON.stringify({ ...m, after: [{ id: 'n', items: ['new'] }] }), 1).relation, 'incomparable')
assert.equal(check(['-'], JSON.stringify({ ...m, after: [] }), 0).restoration.status, 'no_destination')

check(['-'], '{"a":0,"a":1}', 2, 'invalid_json')
check(['-'], Buffer.from([0xef, 0xbb, 0xbf]), 2, 'non_ascii')
check(['-'], JSON.stringify({ ...m, semantics: 'exclusive' }), 2, 'unknown_semantics')
check(['-'], JSON.stringify({ ...m, after: Array(9).fill(m.before[0]) }), 2, 'row_limit')
check(['-'], JSON.stringify({ ...m, after: [{id:'a', items:['bad name']}] }), 2, 'invalid_item')
check(['-'], sample.padEnd(3 * 1024 * 1024, ' '), 0)
check(['-'], sample.padEnd(3 * 1024 * 1024 + 1, ' '), 2, 'wire_limit')
check(['missing-test-input.invalid'], '', 2, 'read_error')
check([], '', 2, 'usage')
check(['--', '-', '--fail-on-loss'], '', 2, 'usage')
check(['--fail-on-loss'], '', 2, 'usage')
check(['-','-'], '', 2, 'usage')
check(['-'], '', 2, 'invalid_json')
check(['-'], Buffer.alloc(2 * 1024 * 1024, 255), 2, 'non_ascii')
check(['-'], Buffer.alloc(3 * 1024 * 1024 + 1, 255), 2, 'wire_limit')
check(['--', '--not-present.json'], '', 2, 'read_error')
check(['--fail-on-loss', '--', '--not-present.json'], '', 2, 'read_error')
check(['--fail-on-loss=1', '-'], '', 2, 'usage')
check(['-'], sample.padEnd(3145727, ' ') + 'é', 2, 'wire_limit')
const zero = check(['-'], JSON.stringify({ ...m, before: [{ id: 'v', items: [] }], after: [] }), 0)
assert.equal(zero.forward[0].status, 'vacant')
assert.equal(zero.restoration.additions, 0)

// A plan that fits must replay on normalized input with no lost request.
function roundtrip(value) {
  const r = check(['-'], JSON.stringify(value), 0)
  assert.equal(r.restoration.fitsLimits, true)
  const normalize = rows => rows.map(({id, items}) => ({ id, items: [...new Set(items)].sort() }))
  const before = normalize(value.before)
  const after = normalize(value.after)
  for (const patch of r.restoration.placements) {
    const target = after.find(row => row.id === patch.target)
    target.items.push(...patch.add)
  }
  const bytes = 2 * value.domain.length + [...before, ...after].reduce(
    (sum, row) => sum + row.id.length + row.items.reduce((n, x) => n + x.length, 0), 0
  )
  assert.equal(bytes, r.restoration.normalizedPairBytes)
  const replay = check(['--fail-on-loss', '-'], JSON.stringify({ ...value, before, after }), 0)
  assert.equal(replay.lost, null)
  assert.equal(replay.restoration.additions, 0)
}
roundtrip(m)
roundtrip({ ...m, before: [{id:'A', items:['a','a','b','c']},{id:'B',items:['d','c']}],
  after: [{id:'a',items:['a','b','d']},{id:'b',items:[]}] })
const cap = Array.from({length:4096}, (_,i)=>String(i))
const wide = check(['-'],JSON.stringify({...m, before:[{id:'s', items:['new','0']}],
  after:[{id:'x',items:cap},{id:'y',items:[]}]}),0)
assert.equal(wide.restoration.fitsRows, false)
assert.equal(wide.restoration.fitsBytes, true)
assert.equal(wide.restoration.additions, 1)
assert.deepEqual(check(['--fail-on-loss', '-'],JSON.stringify({...m, before:[{id:'s', items:['new','0']}],
  after:[{id:'x',items:cap},{id:'y',items:[]}]}),1),wide)
for (const args of [['-h'],['--fail-on-loss','--help'],['--fail-on-loss','--fail-on-loss','-'],['--']]) {
  check(args, '', 2, 'usage')
}
check(['-'], sample.replace('cmake', '\\u4e2d'), 2, 'invalid_item')
const v = check(['-'], JSON.stringify({...m, before:[], after:[{id:'empty',items:[]}]}),0)
assert.equal(v.relation,'equivalent')
assert.equal(v.backward[0].status,'vacant')
check(['-'], JSON.stringify({...m, before:[{id:'x',items:Array(4097).fill('a')}]}),2,'item_limit')
const big = [{id:'a',items:Array(4096).fill('x'.repeat(128))}]
check(['-'], JSON.stringify({...m,before:big,after:big}),2,'pair_budget')
check(['-'], sample + '\x00', 2, 'invalid_json')
check(['-'], sample + 'x', 2, 'invalid_json')
check(['-'], JSON.stringify({...m,before:[{id:'q',items:['\x00']}]}),2,'invalid_item')
check(['--','examples/first.json'], '', 0)
check(['examples/first.json','--fail-on-loss'], '', 2, 'usage')

// Multiple losses survive a one-cell fix. A single witness is not the whole plan.
const multi = {...m, before:[{id:'a',items:['a']},{id:'b',items:['b']},{id:'v',items:[]}],
  after:[{id:'x',items:['c']}]}
const multiple = check(['--fail-on-loss','-'], JSON.stringify(multi), 1)
assert.deepEqual(multiple.lost.request, ['a'])
assert.deepEqual(multiple.gained.request, ['c'])
assert.deepEqual(multiple.restoration.placements[0].add, ['a', 'b'])
roundtrip(multi)
roundtrip({...m,before:[{id:'*',items:['"', ':', ',', '\\', '!', '~']}],
  after:[{id:'x',items:['"',',','\\']},{id:'z',items:['!',':','~']}]})
function longRow(id, n, width) {
  return {id, items:Array.from({length:n}, (_,i)=>(id+i).padEnd(width, id))}
}
for (const [size, width, fitsRows] of [[2040,128,true],[2700,96,false]]) {
  const over = check(['-'],JSON.stringify({...m,before:[longRow('a',size,width),longRow('b',size,width)],
    after:[longRow('x',size,width),longRow('y',size,width)]}),0)
  assert.equal(over.restoration.fitsRows, fitsRows)
  assert.equal(over.restoration.fitsBytes, false)
  assert.equal(over.restoration.fitsLimits, false)
}
for (const [patch,code] of [
  [{before:[...big,{id:'b',items:big[0].items}]},'catalog_budget'],
  [{format:'batchwitness/0'},'unknown_format'], [{other:1},'invalid_envelope'],
  [{domain:'a b'},'invalid_domain'], [{before:[null]},'invalid_row'],
  [{before:[{id:'a',items:[false]}]},'non_string_item'],
  [{before:[{id:'',items:[]}]},'invalid_row_id'],
  [{before:[m.before[0],m.before[0]]},'duplicate_row_id']
]) check(['-'],JSON.stringify({...m,...patch}),2,code)
check(['-'],String.raw`{"foo":0,"\u0066oo":0}`,2,'invalid_json')
check(['-'],sample.replace('cmake','\\u0078'.repeat(128)),0)
check(['-'],'['.repeat(12)+']'.repeat(12),2,'structure_limit')
check(['-'],'{'+Array.from({length:38},(_,i)=>'"'+i+'":0').join(',')+'}',2,'structure_limit')
check(['-'],'['+'0,'.repeat(65555)+'0]',2,'structure_limit')

// Faults are injected into a throwaway copy, never into the generated bridge.
check([''], '', 2, 'usage')
check(['--fail-on-loss', '-'], JSON.stringify({ ...m, after: [] }), 1)
check(['-'], JSON.stringify({ ...m, before: Array(8).fill(m.before[0]), after: Array(9).fill(m.before[0]) }), 2, 'structure_limit')
check(['-'], JSON.stringify({ ...m, before: [{id:'i',items:['a'.repeat(769)]}] }), 2, 'structure_limit')
const help = spawnSync(process.execPath, ['tools/batchwitness.mjs', '--help'], {cwd, encoding: 'utf8'})
assert.equal(help.status, 0)
assert.match(help.stdout, /^Usage:/)
assert.equal(help.stderr, '')
cases++
const sandbox = mkdtempSync(join(cwd, '_build', 'cli-checks-'))
const entry = join(sandbox, 'tools', 'batchwitness.mjs')
const contract = join(sandbox, 'tools', 'audit_contract.mjs')
const dir = join(sandbox, '_build', 'js', 'release', 'build', 'bridge')
const bridge = join(dir, 'bridge.js')
const mock = text => writeFileSync(bridge,
  'export const wireBudget=()=>3145728; export const audit=()=>' + JSON.stringify(text))
mkdirSync(join(sandbox, 'tools'))
mkdirSync(dir, { recursive: true })
copyFileSync(join(cwd, 'tools', 'batchwitness.mjs'), entry)
try {
  check(['-'], sample, 3, 'build_required', sandbox)
  mock(JSON.stringify(file))
  check(['-'], sample, 3, 'engine_error', sandbox)
  copyFileSync(join(cwd, 'tools', 'audit_contract.mjs'), contract)
  unlinkSync(bridge)
  check(['-'], sample, 3, 'build_required', sandbox)
  writeFileSync(bridge, "import './missing-dependency.mjs'")
  check(['-'], sample, 3, 'engine_error', sandbox)
  const source = join(sandbox, '-')
  const outside = spawnSync(process.execPath, [join(cwd,'tools','batchwitness.mjs'), '-'],
    {cwd: sandbox, input: sample, encoding:'utf8', timeout:30000})
  assert.equal(outside.status,0)
  assert.deepEqual(JSON.parse(outside.stdout),file)
  cases++
  writeFileSync(source, sample.padEnd(3145729,' '))
  try {
    check([source], '', 2, 'wire_limit')
    check([sandbox], '', 2, 'read_error')
    // Close the consumer side before the audit process produces output.
    writeFileSync(source, JSON.stringify({...m,before:[longRow('a',4096,88)],after:[{id:'b',items:[]}]}))
    for (const flags of [[],['--fail-on-loss'],['--impact'],['--fail-on-loss','--impact']]) {
      const broken = spawn(process.execPath, ['tools/batchwitness.mjs',...flags,source],
        { cwd, stdio:['ignore','pipe','pipe'], timeout:30000 })
      let stderr = ''
      broken.stderr.on('data', chunk => { stderr += chunk })
      broken.stdout.destroy()
      const code = await new Promise((resolve,reject) => {
        broken.on('error', reject)
        broken.once('close', resolve)
      })
      assert.equal(code, 3, 'a broken stdout must not be a policy rejection')
      assert.equal(stderr, '')
      cases++
    }
  } finally { unlinkSync(source) }
  writeFileSync(source, sample)
  writeFileSync(bridge, 'export const wireBudget=()=>3145728;export const audit=x=>x===' +
    JSON.stringify(sample) + '?' + JSON.stringify(JSON.stringify(file)) + ':""')
  try {
    for (const literal of ['--help', '--fail-on-loss', '--', '--impact']) {
      const path = join(sandbox, literal)
      writeFileSync(path, sample)
      try {
        assert.deepEqual(check(['--', literal], '', 0, undefined, sandbox), file)
      } finally { unlinkSync(path) }
    }
    assert.deepEqual(check(['--', '-'], 'this is not the file', 0, undefined, sandbox), file)
    assert.deepEqual(check(['--fail-on-loss', '--', '-'], 'ignore stdin', 1, undefined, sandbox), file)
  } finally { unlinkSync(source) }
  mock('{')
  check(['-'], sample, 3, 'engine_error', sandbox)
  for (const bad of [
    { ...file, restoration:{...file.restoration, normalizedPairBytes:0} },
    { ...file, restoration:{...file.restoration, maxItems:1} },
    { ...file, lost:{...file.lost,rejected:file.lost.rejected.map(row=>({...row,missing:['cmake']}))} },
    { ...file, restoration:{...file.restoration, placements:file.restoration.placements.map(
      p=>({...p,add:p.add.length ? ['cmake'] : []}))} },
    { ...file, domain: 'different' },
    { format:file.format,status:'invalid',code:'read_error' },
    { format:file.format,status:'invalid',code:'different_domains' },
    { format:file.format,status:'internal',code:'bad_internal' },
    { ...file, debug: 'unexpected' }, { ...file, lost: { ...file.lost, origins: ['no'] } },
    { ...file, lost: { ...file.lost, rejected: [] } },
    { ...file, lost: { ...file.lost, request: ['outside'] } },
    { ...file, lost: null, relation:'equivalent' }, { ...file, backward:[...file.backward].reverse() },
    { ...file, backward:[...file.backward,file.backward[2]] },
    { ...file, forward:[{...file.forward[0],status:'vacant'}] },
    { ...file, backward:[{...file.backward[0],targets:['fake']}, ...file.backward.slice(1)] },
    { ...file, restoration:{...file.restoration,fitsBytes:false,fitsLimits:false} },
    { ...file, restoration:{...file.restoration,maxItems:4097} },
    { ...file, restoration:{...file.restoration,placements:file.restoration.placements.map(
      patch=>({...patch, assigned:['old']}))} },
    { ...file, restoration:{...file.restoration,placements:file.restoration.placements.map(
      patch=>({...patch, assigned:[]}))} },
    { format:file.format,status:'invalid',code:'bad_user_input' },
    { ...file, placementChecked: undefined }, { ...file, witnessesVerified: false },
    { ...file, restoration: { status: 'no_destination', additions: 0 } },
    { ...file, restoration: { status: 'unconstrained_minimum' } },
    { ...file, restoration: { ...file.restoration, additions: -1 } },
    { ...file, domain: '' }, { ...file, lost: { ...file.lost, rejected: [null] } },
    { ...file, lost: 1 }, { ...file, relation: 'expanded' },
    { format: file.format, status: 'invalid', code: 'fault', unsafe: true }
  ]) {
    mock(JSON.stringify(bad))
    check(['--fail-on-loss', '-'], sample, 3, 'engine_error', sandbox)
  }
  mock(JSON.stringify({format: file.format, status:'internal', code:'witness_disagreement'}))
  check(['-'], sample, 3, 'witness_disagreement', sandbox)
  writeFileSync(bridge, 'export const x =')
  check(['-'], sample, 3, 'engine_error', sandbox)
  writeFileSync(bridge, 'throw new Error("truncated")')
  check(['-'], sample, 3, 'engine_error', sandbox)
  writeFileSync(bridge, 'export const wireBudget=()=>3145728;export function audit(){throw Error()}')
  check(['-'], sample, 3, 'engine_error', sandbox)
  writeFileSync(bridge, 'export const wireBudget=()=>NaN;export const audit=()=>0')
  check(['-'], sample, 3, 'engine_error', sandbox)
  writeFileSync(bridge, 'export const wireBudget=()=>512;export const audit=()=>0')
  check(['-'], sample, 3, 'engine_error', sandbox)
} finally {
  // Only the temporary files and empty directories owned by this one test.
  for (const name of [entry, contract, bridge]) {
    try { unlinkSync(name) } catch (e) { if (e.code !== 'ENOENT') throw e }
  }
  for (const name of ['tools', '_build/js/release/build/bridge', '_build/js/release/build',
    '_build/js/release', '_build/js', '_build', '.']) rmdirSync(join(sandbox, name))
}
console.log('CLI checks passed:', cases)
