// Build a self-contained file with no imports, network requests or CDN assets.
import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync } from 'node:fs'

const file = key => new URL('../' + key, import.meta.url)
const read = key => readFileSync(file(key), 'utf8').replaceAll('\r\n','\n')
// MoonBit currently emits equivalent exponent literals with platform-specific
// zero padding. Canonicalize that harmless spelling before hashing and
// embedding the bridge so the public artifact is reproducible across hosts.
const bridge = read('_build/js/release/build/bridge/bridge.js').replace(
  /\b(\d+(?:\.\d+)?[eE][+-])0+(\d+)\b/g,
  (_, prefix, exponent) => prefix + String(Number(exponent))
)
const digest = createHash('sha256').update(bridge).digest('hex')
const footer = /\bexport\s*\{([^}]+)\}\s*;?\s*$/.exec(bridge)
if (!footer || /^\s*(?:import|export)\b/m.test(bridge.slice(0,footer.index))) {
  throw Error('Expected a self-contained MoonBit JS library with one export list')
}
const expected = new Set(['audit', 'impact', 'probe', 'probeItems', 'wireBudget'])
const links = new Map()
for (const part of footer[1].split(',')) {
  if (!part.trim()) continue
  const match = /^([A-Za-z_$][\w$]*)(?:\s+as\s+(\w+))?$/.exec(part.trim())
  const alias = match && (match[2] || match[1])
  if (!expected.has(alias) || links.has(alias)) {
    throw Error('Unexpected bridge symbol')
  }
  links.set(alias, match[1])
}
if (links.size !== expected.size) throw Error('Incomplete release build')
const bindings = [...links].map(([alias, name]) => alias + ':' + name).join(',')
const engine = 'const engine = (() => {\n"use strict";\n' + bridge.slice(0, footer.index) +
  '\nreturn Object.freeze({' + bindings + '});\n})();\nconst digest = "' + digest + '";'
const names = ['first', 'runner-focus', 'runner-full', 'runner-day',
  'wheel-focus', 'wheel-exact', 'wheel-broad', 'paths']
const samples = Object.fromEntries(names.map(k => [k, JSON.parse(read('examples/' + k + '.json'))]))
const data = JSON.stringify(samples).replaceAll('<', '\\u003c')
const credits = [
  'BatchWitness 0.1.0 · https://github.com/Dreamt-Deer-Waking-Fish/batchwitness',
  read('LICENSE'),
  'MoonBit core · licensed under Apache 2.0 · https://github.com/moonbitlang/core',
  read('third_party/moonbit-core/LICENSE'),
  read('third_party/moonbit-core/NOTICE'),
  'Examples · feature projections, no upstream executables',
  'Ubuntu inventory facts · https://github.com/actions/runner-images',
  read('third_party/runner-images/LICENSE'),
  'Wheel filename facts · https://github.com/PrefectHQ/prefect · Apache 2.0',
  'Two path names · https://github.com/moby/moby · Apache 2.0 · hypothetical grouping',
  'Source revisions and digests · see examples/README.md in the source tree',
  read('examples/sources.json')
].join('\n').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;')
function validator(path, name) {
  const declaration = 'export function ' + name + '('
  const source = read(path)
  const body = source.replace(declaration, 'function ' + name + '(')
  if (source === body || /^\s*(?:import|export)\b/m.test(body)) {
    throw Error('Expected one standalone validator in ' + path)
  }
  return 'const ' + name + ' = (() => {\n' + body + '\nreturn ' + name + '\n})();\n'
}
const model = '"use strict";\n' + validator('tools/audit_contract.mjs', 'validateAudit') +
  validator('tools/impact_contract.mjs', 'validateImpact') + read('demo/model.js') +
  '\nconst session = makeSession(engine,' + data + ',digest);'
let source = read('demo/index.html')
if (!source.includes("default-src 'none'") || !source.includes("connect-src 'none'") ||
    !source.includes("form-action 'none'") || !source.includes("base-uri 'none'")) {
  throw Error('Missing offline page policy')
}
const style = read('demo/style.css')
if (/@import|url\s*\(/i.test(style)) throw Error('Use inline styles without URL dependencies')
for (const [marker, code] of Object.entries({
  STYLES:style, ENGINE:engine, MODEL:model, NOTICES:credits,
  APPLICATION:['demo/impact.js','demo/proof.js','demo/app.js'].map(read).join('\n')
})) {
  const hole = '/* ' + marker + ' */'
  if (source.split(hole).length !== 2 || /<\/(script|style)/i.test(code)) throw Error('Unsafe template ' + marker)
  source = source.replace(hole, () => code)
}
if (/<(?:script|link|img)\b[^>]*(?:src|href)\s*=\s*["'](?!data:)/i.test(source)) throw Error('External asset')
writeFileSync(file('_build/batchwitness.html'), source)
console.log('Built _build/batchwitness.html from MoonBit JS', digest)
