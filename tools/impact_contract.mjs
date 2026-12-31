// Replay a successful bridge result against a manifest already accepted by
// MoonBit. This function is self-contained so the offline page can use the
// same check. It checks bounds and evidence, not optimality or a full recount.
export function validateImpact(report, input) {
  const require = valid => { if (!valid) throw Error('impact_contract') }
  const fields = (obj, keys) => {
    require(obj && typeof obj === 'object' && !Array.isArray(obj) &&
      Object.keys(obj).length === keys.length && keys.every(k => Object.hasOwn(obj, k)))
  }
  const same = (a, b) => Array.isArray(a) && a.length === b.length && a.every((x, i) => b[i] === x)
  const name = x => typeof x === 'string' && /^[!-~]{1,128}$/.test(x)
  const number = (s, max = 34) => {
    require(typeof s === 'string' && s.length <= max && /^(0|[1-9][0-9]*)$/.test(s))
    return BigInt(s)
  }
  const choose = (n, k) => {
    if (k > n) return 0n
    let c = 1n
    for (let i = 1; i <= k; i++) c = c * BigInt(n - i + 1) / BigInt(i)
    return c
  }
  fields(report, ['format','status','domain','semantics','full','retained'])
  require(report.format === 'batchwitness/impact/1' && report.status === 'ok' &&
    input.format === 'batchwitness/1' && input.semantics === 'independent' &&
    report.semantics === input.semantics && name(input.domain) && report.domain === input.domain)
  const table = rows => {
    require(Array.isArray(rows) && rows.length <= 8)
    const ids = new Set()
    return rows.map(({id,items}) => {
      require(name(id) && !ids.has(id) && Array.isArray(items) && items.length <= 4096 && items.every(name))
      ids.add(id)
      return {id, items:new Set(items)}
    }).sort((a,b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0)
  }
  const before = table(input.before), after = table(input.after)
  const vocabulary = rows => new Set(rows.flatMap(r => [...r.items]))
  const a = vocabulary(before), b = vocabulary(after)
  const full = new Set([...a, ...b]), common = new Set([...a].filter(x => b.has(x)))
  // A kept request lives in some intersection of one row from each side.
  // Projecting onto common names cannot change any of these intersections.
  const overlaps = before.flatMap(row => after.map(target => {
    let width = 0
    for (const x of row.items) if (target.items.has(x)) width++
    return width
  }))
  const contains = (row, items) => items.every(name => row.items.has(name))
  const change = (from, to, minWidth = 1) => from.some(row =>
    row.items.size >= minWidth && !to.some(t => contains(t, [...row.items])))
  const sample = (from, to, request, k, universe, count) => {
    if (!count) return require(request === null)
    require(Array.isArray(request) && request.length === k &&
      request.every((x, i) => universe.has(x) && (!i || request[i - 1] < x)) &&
      from.some(r => contains(r, request)) && !to.some(r => contains(r, request)))
  }
  const witness = (from, to, w, first) => {
    require(Boolean(first) === change(from, to))
    if (!first) return require(w === null)
    fields(w, ['request','origins','rejected'])
    require(same(w.request, first) && first.length <= Math.max(1, to.length) &&
      same(w.origins, from.filter(row => contains(row, first)).map(row => row.id)) &&
      Array.isArray(w.rejected) && w.rejected.length === to.length)
    for (const [i, gap] of w.rejected.entries()) {
      fields(gap, ['target','missing'])
      require(gap.target === to[i].id && same(gap.missing, first.filter(x => !to[i].items.has(x))))
    }
    // For each indispensable item a target must lack only that item.
    require(!to.length || first.every(x => w.rejected.some(g => same(g.missing, [x]))))
  }
  // A ninth-or-larger request must fit one row on its accepting side.
  const tail = n => {
    if (n <= 8) return 0n
    let wider = (1n << BigInt(n)) - 1n
    for (let k = 1; k <= 8; k++) wider -= choose(n, k)
    return wider
  }
  // The largest single row gives a lower bound, the sum over rows an upper.
  // k = 0 represents all sizes above eight, separate from the eight slices.
  const capacity = (n, k) => k ? choose(n, k) : tail(n)
  const bounds = (widths, k, accepted) => {
    let upper = 0n
    for (const width of widths) {
      const n = capacity(width, k)
      require(n <= accepted)
      upper += n
    }
    require(accepted <= upper)
  }
  const categories = ['kept','lost','gained']
  function scope(s, universe, left, right) {
    fields(s, ['names','totals','lost','gained','bySize'])
    fields(s.totals, categories)
    require(s.names === universe.size && Array.isArray(s.bySize) && s.bySize.length === 8)
    const totals = categories.map(key => number(s.totals[key], 1234))
    const [, lost, gained] = totals
    const rest = totals.slice()
    const oldWidths = left.map(r => r.items.size), newWidths = right.map(r => r.items.size)
    let firstLoss, firstGain
    for (const [i, row] of s.bySize.entries()) {
      const k = i + 1
      fields(row, ['size','possible',...categories,'neither','lostExample','gainedExample'])
      const counts = categories.map(key => number(row[key]))
      const [both, gone, added] = counts
      const possible = number(row.possible)
      require(row.size === k && possible === choose(s.names, k) &&
        both + gone + added + number(row.neither) === possible)
      if (k === 1) {
        require(both === BigInt(common.size) &&
          gone === BigInt(universe === full ? a.size - common.size : 0) &&
          added === BigInt(universe === full ? b.size - common.size : 0))
      }
      bounds(oldWidths, k, both + gone)
      bounds(newWidths, k, both + added)
      if (universe === full) bounds(overlaps, k, both)
      sample(left, right, row.lostExample, k, universe, gone)
      sample(right, left, row.gainedExample, k, universe, added)
      firstLoss ??= row.lostExample
      firstGain ??= row.gainedExample
      counts.forEach((value, j) => { rest[j] -= value })
    }
    const [keepTail, loseTail, gainTail] = rest
    require(rest.every(x => x >= 0n) && (lost > 0n) === Boolean(firstLoss) &&
      (gained > 0n) === Boolean(firstGain))
    require(keepTail + loseTail + gainTail <= tail(s.names))
    bounds(oldWidths, 0, keepTail + loseTail)
    bounds(newWidths, 0, keepTail + gainTail)
    if (universe === full) bounds(overlaps, 0, keepTail)
    // A stranded wide row is itself a change of size > 8. Conversely any
    // such change lives in a wide row that no opposite row can cover.
    require((loseTail > 0n) === change(left, right, 9) &&
      (gainTail > 0n) === change(right, left, 9))
    witness(left, right, s.lost, firstLoss)
    witness(right, left, s.gained, firstGain)
    return {kept:keepTail, lost:loseTail, gained:gainTail}
  }
  const project = rows => rows.map(({id, items}) => ({id, items:new Set([...items].filter(x => common.has(x)))}))
  const allTail = scope(report.full, full, before, after)
  const commonTail = scope(report.retained, common, project(before), project(after))
  // Every additional loss uses an old-only name. The gain side is symmetric.
  const compare = (all, shared, k) => {
    const lost = BigInt(all.lost) - BigInt(shared.lost)
    const gained = BigInt(all.gained) - BigInt(shared.gained)
    const base = capacity(common.size, k)
    require(all.kept === shared.kept && lost >= 0n && gained >= 0n &&
      lost <= capacity(a.size, k) - base && gained <= capacity(b.size, k) - base)
  }
  compare(allTail, commonTail, 0)
  report.full.bySize.forEach((row, i) => {
    const retained = report.retained.bySize[i]
    compare(row, retained, i + 1)
    require(BigInt(row.neither) >= BigInt(retained.neither))
  })
  return true
}
