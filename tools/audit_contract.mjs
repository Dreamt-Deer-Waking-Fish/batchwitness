// Shared by the browser and CLI. Only an accepted input reaches this replay.
const name = v => typeof v === 'string' && /^[!-~]{1,128}$/.test(v)
const natural = v => Number.isSafeInteger(v) && v >= 0
const names = v => Array.isArray(v) && v.every((s, i) => name(s) && (!i || v[i - 1] < s))

const exact = (value, fields) => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).length === fields.length &&
  fields.every(k => Object.hasOwn(value, k))
const ids = rows => rows.map(r => r.source)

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
function replay(r, input) {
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

export function validateAudit(r, input) {
  if (r?.format !== 'batchwitness/report/1') return false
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
  return rel === r.relation && replay(r, input)
}
