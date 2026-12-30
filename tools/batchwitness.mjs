#!/usr/bin/env node
import { createReadStream } from 'node:fs'

const args = process.argv.slice(2)
// Pick the envelope even for usage errors. A name following -- is literal.
const separator = args.indexOf('--')
const impact = args.slice(0, separator < 0 ? args.length : separator).includes('--impact')
const format = impact ? 'batchwitness/impact/1' : 'batchwitness/report/1'
const fail = (code, status = 'invalid') => ({ format, status, code })
const usage = 'Usage: node tools/batchwitness.mjs [--impact] [--fail-on-loss] [--] FILE|-'

async function read(source, cap, literal) {
  const stream = !literal && source === '-' ? process.stdin : createReadStream(source)
  const chunks = []
  let count = 0
  for await (const bytes of stream) {
    count += bytes.length
    if (count > cap) return fail('wire_limit')
    chunks.push(bytes)
  }
  // Preserve bytes one for one, including non-ASCII values rejected by MoonBit.
  return Buffer.concat(chunks, count).toString('latin1')
}

const name = v => typeof v === 'string' && /^[!-~]{1,128}$/.test(v)
const natural = v => Number.isSafeInteger(v) && v >= 0
const names = v => Array.isArray(v) && v.every((s, i) => name(s) && (!i || v[i - 1] < s))

const exact = (value, fields) => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).length === fields.length &&
  fields.every(k => Object.hasOwn(value, k))
const ids = rows => rows.map(r => r.source)
const errors = {
  invalid: new Set(('wire_limit non_ascii invalid_json structure_limit invalid_envelope ' +
    'unknown_format invalid_domain unknown_semantics invalid_row non_string_item ' +
    'row_limit invalid_row_id duplicate_row_id item_limit invalid_item catalog_budget ' +
    'pair_budget').split(' ')),
  internal: new Set(('inconsistent_pair witness_disagreement coverage_disagreement ' +
    'placement_disagreement report_disagreement').split(' '))
}

function isClaim(value, sources, targets) {
  const stranded = ids(sources.filter(r => r.status === 'stranded'))
  if (!stranded.length) return value === null
  return exact(value, ['request', 'origins', 'rejected']) && names(value.request) &&
    value.request.length > 0 && value.request.length <= Math.max(targets.length, 1) &&
    names(value.origins) && value.origins.length > 0 &&
    value.origins.every(id => stranded.includes(id)) && Array.isArray(value.rejected) &&
    value.rejected.length === targets.length && value.rejected.every((r, i) =>
      exact(r, ['target', 'missing']) && r.target === targets[i].source &&
      names(r.missing) && r.missing.length > 0 && r.missing.every(s => value.request.includes(s)))
}

function routes(xs, targets) {
  return Array.isArray(xs) && xs.length <= 8 && Array.isArray(targets) &&
    targets.length <= 8 && names(ids(xs)) && xs.every(r =>
      exact(r, ['source', 'status', 'targets']) && names(r.targets) &&
      r.targets.every(id => targets.some(t => t.source === id && t.status !== 'vacant')) &&
      (r.status === 'fits' ? r.targets.length > 0
        : ['stranded', 'vacant'].includes(r.status) && !r.targets.length))
}

function plan(p, lost, sources, targets) {
  if (!targets.length && lost !== null) {
    return exact(p, ['status']) && p.status === 'no_destination'
  }
  if (!exact(p, ['status', 'additions', 'maxItems', 'normalizedPairBytes', 'fitsRows',
    'fitsBytes', 'fitsLimits', 'placements']) || p.status !== 'unconstrained_minimum' ||
      !natural(p.additions) || p.additions > 32768 || !natural(p.maxItems) ||
      !natural(p.normalizedPairBytes) || p.normalizedPairBytes > 2097152 ||
      p.fitsRows !== (p.maxItems <= 4096) || p.fitsBytes !== (p.normalizedPairBytes <= 1048576) ||
      p.fitsLimits !== (p.fitsRows && p.fitsBytes) ||
      !Array.isArray(p.placements) || p.placements.length !== targets.length ||
      (p.additions === 0) !== (lost === null)) return false
  const todo = new Set(ids(sources.filter(r => r.status !== 'vacant')))
  return p.placements.every((v, i) => exact(v, ['target', 'assigned', 'add']) &&
      v.target === targets[i].source && names(v.add) && names(v.assigned) &&
      v.add.length <= p.maxItems && (!v.add.length || v.assigned.length > 0) &&
      v.assigned.every(id => todo.delete(id))) && !todo.size &&
    p.additions === p.placements.reduce((n, v) => n + v.add.length, 0)
}

// Catch transport or stale-bridge mismatches against the input itself.
// Only accepted documents reach this bounded second parse. The MoonBit
// library is still responsible for decoding errors and finding both optima.
function replay(r, source) {
  const input = JSON.parse(source)
  if (input.domain !== r.domain || input.format !== 'batchwitness/1' ||
      input.semantics !== r.semantics) return false
  const byID = rows => new Map(rows.map(x => [x.id, new Set(x.items)]))
  const a = byID(input.before)
  const b = byID(input.after)
  const same = (a, b) => a.length === b.length && a.every((name, i) => name === b[i])
  const matches = (t, request) => [...t.keys()].filter(id =>
    request.length && request.every(x => t.get(id).has(x))).sort()
  for (const [from, to, list, claim] of [[a, b, r.forward, r.lost], [b, a, r.backward, r.gained]]) {
    if (!same(ids(list), [...from.keys()].sort())) return false
    for (const row of list) {
      const items = [...from.get(row.source)]
      if ((row.status === 'vacant') !== !items.length ||
          !same(row.targets, matches(to, items))) return false
    }
    if (!claim) continue
    if (!same(claim.origins, matches(from, claim.request))) return false
    for (const gap of claim.rejected) {
      if (!same(gap.missing, claim.request.filter(x => !to.get(gap.target).has(x)))) return false
    }
    if (to.size && !claim.request.every(x =>
      claim.rejected.some(g => g.missing.length === 1 && g.missing[0] === x))) return false
  }
  const p = r.restoration
  if (p.status === 'no_destination') return true
  for (const entry of p.placements) {
    const dest = b.get(entry.target)
    const missing = new Set()
    for (const id of entry.assigned) {
      for (const x of a.get(id)) if (!dest.has(x)) missing.add(x)
    }
    if (!same(entry.add, [...missing].sort())) return false
    for (const x of missing) dest.add(x)
  }
  let bytes = 2 * r.domain.length
  for (const [id, items] of [...a, ...b]) {
    bytes += id.length
    for (const item of items) bytes += item.length
  }
  return p.normalizedPairBytes === bytes && p.maxItems === Math.max(0, ...[...b.values()].map(s => s.size))
}

function consistent(r, source, validateImpact) {
  if (r?.format !== format) return false
  if (r.status === 'invalid' || r.status === 'internal') {
    return exact(r, ['format', 'status', 'code']) && (impact && r.status === 'internal'
      ? r.code === 'impact_disagreement' : errors[r.status].has(r.code))
  }
  if (impact) return validateImpact(r, JSON.parse(source))
  if (!exact(r, ['format', 'status', 'domain', 'semantics', 'relation', 'forward',
    'backward', 'lost', 'gained', 'witnessesVerified', 'placementChecked', 'restoration']) ||
      r.status !== 'ok' || !name(r.domain) || r.semantics !== 'independent' ||
      r.witnessesVerified !== true || r.placementChecked !== true ||
      !routes(r.forward, r.backward) || !routes(r.backward, r.forward) ||
      !isClaim(r.lost, r.forward, r.backward) || !isClaim(r.gained, r.backward, r.forward) ||
      !plan(r.restoration, r.lost, r.forward, r.backward)) return false
  const rel = r.lost === null
    ? r.gained === null ? 'equivalent' : 'expanded'
    : r.gained === null ? 'reduced' : 'incomparable'
  return rel === r.relation && replay(r, source)
}

// A closed output stream must not look like a policy rejection.
process.stdout.on('error', () => { process.exitCode = 3 })

async function run() {
  if (args.length === 1 && args[0] === '--help') {
    console.log(usage + '\nAll results use stdout. The loss gate exits 1 on any lost request in the full input.' +
      '\n--impact gives exact counts and examples for all names and for names retained on both sides.' +
      '\nUse either order for the two flags. After -- even a single - is a file name.' +
      '\nLost and gained each identify one minimum witness, never an exhaustive list.' +
      '\nplacementChecked verifies the assignment and its accounting, not optimality.')
    return
  }
  let gate = false, counts = false
  while (args.length) {
    if (args[0] === '--fail-on-loss' && !gate) gate = true
    else if (args[0] === '--impact' && !counts) counts = true
    else break
    args.shift()
  }
  const literal = args[0] === '--'
  if (literal) args.shift()
  let result = fail('usage')
  if (args.length === 1 && args[0] && (literal || args[0] === '-' || !args[0].startsWith('-'))) {
    let audit, cap, engine, validateImpact
    try {
      engine = await import('../_build/js/release/build/bridge/bridge.js')
      audit = impact ? engine.impact : engine.audit
      if (impact) {
        validateImpact = (await import('./impact_contract.mjs')).validateImpact
        if (typeof validateImpact !== 'function') throw new Error('validator')
      }
      cap = engine.wireBudget()
      if (typeof audit !== 'function' || cap !== 3145728) {
        throw new Error('bridge')
      }
    } catch (error) {
      const code = error.code === 'ERR_MODULE_NOT_FOUND' ? 'build_required' : 'engine_error'
      console.log(JSON.stringify(fail(code, 'internal')))
      process.exitCode = 3
      return
    }
    let raw
    try {
      raw = await read(args[0], cap, literal)
    } catch {
      raw = fail('read_error')
    }
    try {
      result = typeof raw === 'string' ? JSON.parse(audit(raw)) : raw
      if (typeof raw === 'string' && !consistent(result, raw, validateImpact)) throw new Error('report contract')
    } catch {
      result = fail('engine_error', 'internal')
    }
  }
  process.exitCode = result.status === 'internal' ? 3
    : result.status === 'invalid' ? 2
    : gate && (impact ? result.full : result).lost !== null ? 1 : 0
  console.log(JSON.stringify(result))
}

await run()
