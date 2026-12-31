// All judgments and query matches come from the compiled MoonBit library.
// The view manages only immutable copies, experiment context and labels.
// Only six public starting positions exist. Fragments never carry user input.
function openingStory(hash) {
  for (const key of ['first', 'runner-day', 'wheel-broad']) {
    if (hash === '#en/' + key) return {key, english:true}
    if (hash === '#zh/' + key) return {key, english:false}
  }
  return null
}

function fraction(part, whole) {
  const d = BigInt(whole), n = BigInt(part)
  if (n < 0n || n > d) throw Error('invalid_fraction')
  if (!d) return null
  if (!n) return '0%'
  if (n === d) return '100%'
  // Round to the nearest basis point, preserving strict endpoints.
  const scaled = n * 10000n
  if (scaled < d) return '<0.01%'
  if (scaled > 9999n * d) return '>99.99%'
  const basis = (scaled + d / 2n) / d
  const digits = String(basis % 100n).padStart(2,'0').replace(/0+$/,'')
  const approx = scaled % d ? '≈' : ''
  return approx + String(basis / 100n) + (digits ? '.' + digits : '') + '%'
}

function sizeSummary(scope, size) {
  if (!Number.isInteger(size) || size < 1 || size > 8) throw Error('invalid_size')
  const s = scope.bySize[size - 1]
  const old = String(BigInt(s.kept) + BigInt(s.lost))
  const next = String(BigInt(s.kept) + BigInt(s.gained))
  return {s, old, next, lostShare:fraction(s.lost, old), gainedShare:fraction(s.gained, next)}
}

function makeSession(engine, samples, digest) {
  // All inputs to seal are bounded, acyclic JSON. Immutable snapshots may
  // safely share an unchanged subtree with the original document.
  const seal = value => {
    if (value && typeof value === 'object' && !Object.isFrozen(value)) {
      for (const item of Object.values(value)) seal(item)
      Object.freeze(value)
    }
    return value
  }
  const labels = {
    first: ['入门 · 三件工具', 'Start · Three tools',
      '合成示例。每对工具都能找到一行，三件放在一起就不同了。',
      'Synthetic example. Each pair fits somewhere. Try all three together.'],
    'runner-focus': ['Ubuntu · 只看三个版本', 'Ubuntu · Three requirements',
      '2026-11-27 12:33 UTC。只选三个条件，GNU C++ 按主版本分组。其他工具未参与。',
      '27 Nov 2026, 12:33 UTC. Three chosen predicates, GNU C++ grouped by major version.'],
    'runner-full': ['Ubuntu · 同时点的完整提取', 'Ubuntu · All extracted names',
      '与三项投影是同一对清单。按五个栏目提取，旧 158 种、新 173 种标识。未覆盖整个镜像。',
      'Same snapshots, five selected sections. 158 old and 173 new identifiers. This is a partial inventory.'],
    'runner-day': ['Ubuntu · 同日稍后更新', 'Ubuntu · Later that day',
      '沿用同一起点和提取规则，纳入当天 18:39 UTC 前后另外两份文件的更新。时间指文档提交。',
      'Same starting point and extraction. Includes two further edits around 18:39 UTC. These are document times.'],
    'wheel-focus': ['Prefect · 三个包名', 'Prefect · Three packages',
      '窄标签下只看三个包。各侧按自己的锁定版本检查 wheel 文件名。W13 是 Windows x64 上的 CPython 3.13。',
      'Narrow tags and three package names at each lock’s own versions. W13 means CPython 3.13 on Windows x64.'],
    'wheel-exact': ['Prefect · 窄标签', 'Prefect · Narrow tags',
      '346 个共同名称里，两侧各 37 个有符合窄标签的文件。平台允许选择，仅检查文件名。',
      'Of 346 shared names, 37 have a named file per side under narrow tags. Free platform choice. Filenames only.'],
    'wheel-broad': ['Prefect · 放宽标签', 'Prefect · Broader tags',
      '同一对锁文件，放宽标签后两侧各覆盖 343 个名称。排除新增、消失或多版本分叉的包名。',
      'Same locks, broader tags. 343 names per side. Excludes added, removed and multiply defined packages.'],
    paths: ['Moby · 假设分组', 'Moby · Hypothetical split',
      '两个实际文件名，分组是假设。只看完整路径，不执行通配符或仓库标签规则。',
      'Two actual filenames with a hypothetical grouping. Literal paths only. No glob or label evaluation.'],
    custom: ['本地输入', 'Your input',
      '自行提供的清单。标识符按原样比较。切换示例将丢弃这份临时输入。',
      'Local manifest. All tokens are literal. Switching to a fixture discards this temporary input.']
  }
  seal(labels)
  const keys = seal(Object.keys(samples))
  if (!labels.custom || keys.length !== 8 ||
      Object.keys(labels).some(k => k !== 'custom' && !keys.includes(k))) throw Error('fixture set')
  let state
  const view = (key, original, reversed, raw, patches) => {
    const report = JSON.parse(engine.audit(raw))
    if (report.status !== 'ok') throw Error(report.code || 'engine_error')
    const input = JSON.parse(raw)
    const impact = JSON.parse(engine.impact(raw))
    validateImpact(impact, input)
    // Both reports share the same witness serializer and the same raw bytes.
    if (report.domain !== impact.domain || report.semantics !== impact.semantics ||
        report.format !== 'batchwitness/report/1' || report.witnessesVerified !== true ||
        report.placementChecked !== true || ['lost','gained'].some(key =>
          JSON.stringify(report[key]) !== JSON.stringify(impact.full[key]))) {
      throw Error('impact_disagreement')
    }
    if (!validateAudit(report, input)) throw Error('audit_contract')
    const names = [...new Set([...input.before, ...input.after].flatMap(r => r.items))].sort()
    return seal({ key, original:original ?? input, reversed, input, patches, raw, report, impact, names })
  }
  function choose(key, draft) {
    if (key !== 'custom' && !keys.includes(key)) throw Error('fixture')
    const raw = key === 'custom' ? draft : JSON.stringify(samples[key])
    if (typeof raw !== 'string') throw Error('invalid_json')
    state = view(key, null, false, raw, null)
  }
  function reverse() {
    const {input, key, reversed, original, patches} = state
    const flipped = { ...input, before: input.after, after: input.before }
    state = view(key, original, !reversed, JSON.stringify(flipped), patches)
  }
  function apply() {
    const { key, reversed, original, input, report } = state
    const p = report.restoration
    if (state.patches || !report.lost || !p.fitsLimits) throw Error('invalid_patch')
    const normalized = rows => rows.map(r => ({ id:r.id, items:[...new Set(r.items)].sort() }))
    const before = normalized(input.before)
    const after = normalized(input.after)
    const edits = []
    for (const item of p.placements) {
      if (!item.add.length) continue
      const dest = after.find(r => r.id === item.target)
      if (!dest || new Set([...dest.items, ...item.add]).size !== dest.items.length + item.add.length) {
        throw Error('invalid_placement')
      }
      dest.items = [...dest.items, ...item.add].sort()
      edits.push({target: item.target, add: [...item.add]})
    }
    const patches = { side: reversed ? 'original_before' : 'original_after',
      normalization:'unique_sorted_items_both_sides', edits }
    const next = view(key, original, reversed, JSON.stringify({...input,before,after}), patches)
    if (next.report.lost || next.report.restoration.additions !== 0) throw Error('replay_failed')
    state = next
  }
  function select(names) {
    // Read each position once. Query and export the very same plain array.
    if (!Array.isArray(names)) throw Error('invalid_query')
    const count = names.length
    if (!Number.isInteger(count) || count < 0 || count > 4096) throw Error('invalid_query')
    const request = []
    for (let i = 0; i < count; i++) {
      const token = names[i]
      if (typeof token !== 'string' || !token || token.length > 128 || /[^\x21-\x7e]/.test(token)) {
        throw Error('invalid_query')
      }
      request.push(token)
    }
    if (!count) return { request, matches:null }
    const matches = JSON.parse(engine.probeItems(state.raw, request))
    if (matches === null) throw Error('invalid_query')
    return { request, matches }
  }
  function match(names) {
    return select(names).matches
  }
  function snapshot(request) {
    const selection = select(request)
    const { key, reversed, original, input, report, patches } = state
    const sourceIsOld = !reversed
    const simulatedRole = !patches ? null :
      ((patches.side === 'original_before') === sourceIsOld ? 'source' : 'target')
    // A caller may keep and edit the exported object. Detach every nested value.
    return JSON.parse(JSON.stringify({
      format:'batchwitness/experiment/1', fixture:key, engineSha256:digest,
      simulatedRole,
      mode: patches ? 'simulation' : key === 'custom' ? 'local' : 'fixture',
      orientation: reversed ? 'after_to_before' : 'before_to_after',
      scope: labels[key][3], constraint:'One whole row, independent names. No installation claim.',
      original, patches, input, report, selection
    }))
  }
  function reset() {
    state = view(state.key, state.original, false, JSON.stringify(state.original), null)
  }
  function impactSnapshot() {
    return JSON.parse(JSON.stringify(state.impact))
  }
  choose('first')
  return Object.freeze({ keys, labels, get state() { return state }, choose, reverse, apply, match, snapshot, impactSnapshot, reset })
}
