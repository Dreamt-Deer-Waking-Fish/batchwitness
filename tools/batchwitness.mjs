#!/usr/bin/env node
import { createReadStream, existsSync } from 'node:fs'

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

const exact = (value, fields) => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).length === fields.length &&
  fields.every(k => Object.hasOwn(value, k))
const errors = {
  invalid: new Set(('wire_limit non_ascii invalid_json structure_limit invalid_envelope ' +
    'unknown_format invalid_domain unknown_semantics invalid_row non_string_item ' +
    'row_limit invalid_row_id duplicate_row_id item_limit invalid_item catalog_budget ' +
    'pair_budget').split(' ')),
  internal: new Set(('inconsistent_pair witness_disagreement coverage_disagreement ' +
    'placement_disagreement report_disagreement').split(' '))
}

function consistent(r, source, validate) {
  if (r?.format !== format) return false
  if (r.status === 'invalid' || r.status === 'internal') {
    return exact(r, ['format', 'status', 'code']) && (impact && r.status === 'internal'
      ? r.code === 'impact_disagreement' : errors[r.status].has(r.code))
  }
  return validate(r, JSON.parse(source))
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
    let audit, cap, engine, validate
    const bridge = new URL('../_build/js/release/build/bridge/bridge.js',import.meta.url)
    try {
      engine = await import(bridge.href)
      audit = impact ? engine.impact : engine.audit
      validate = impact ? (await import('./impact_contract.mjs')).validateImpact
        : (await import('./audit_contract.mjs')).validateAudit
      if (typeof validate !== 'function') throw new Error('validator')
      cap = engine.wireBudget()
      if (typeof audit !== 'function' || cap !== 3145728) {
        throw new Error('bridge')
      }
    } catch (error) {
      // A missing contract cannot be repaired by rebuilding the MoonBit bridge.
      const code = !engine && error?.code === 'ERR_MODULE_NOT_FOUND' && !existsSync(bridge)
        ? 'build_required' : 'engine_error'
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
      if (typeof raw === 'string' && !consistent(result, raw, validate)) throw new Error('report contract')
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
