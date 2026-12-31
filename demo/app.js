// Render identifiers only as text. The experiment never changes the originals.
const $ = id => document.getElementById(id)
const on = (id, fn) => { $(id).onclick = fn }
let en = false
let chosen = []
let rawPage = 0
let limit = 12
let lastError = ''
let cancelled = false
const say = (cn, english) => en ? english : cn
function el(tag, text, cls) {
  const item = document.createElement(tag)
  if (text !== undefined) item.textContent = text
  if (cls) item.className = cls
  return item
}
function btn(label, fn, cls) {
  const item = el('button', label, cls)
  item.type = 'button'
  item.onclick = fn
  return item
}
const label = name => session.state.key.startsWith('runner-') ? decodeURIComponent(name) : name
const pretty = s => JSON.stringify(s, null, 2)
function pills(values) {
  const div = el('div', undefined, 'pillbox')
  for (const token of values) {
    const c = el('code', label(token))
    c.title = token
    div.append(c)
  }
  return div
}
function resetView(preserve = null) {
  if (preserve) exampleSource = 'replay'
  chosen = preserve ? [...preserve] : beginExample()
  lastError = ''
  cancelled = false
  $('find').value = ''
  $('chooser').open = false
  $('totals').open = false
  $('details').open = false
  rawPage = 0
  limit = 12
  render()
}
function showError(code) {
  lastError = code || 'engine_error'
  render()
}
function chooseNames(values, source = null) {
  exampleSource = source
  chosen = [...values].sort()
  updateQuery()
  if ($('details').open && rawPage === 3) renderRaw()
}
function toggle(token, quick = false) {
  const prev = document.activeElement
  chooseNames(chosen.includes(token) ? chosen.filter(v => v !== token) : [...chosen,token])
  if (session.state.key === 'first' && chosen.length) setSize(chosen.length)
  if (quick) return
  if (prev?.tagName === 'BUTTON') {
    const next = [...document.querySelectorAll('.chips button')].find(b => b.title === token)
    if (next) next.focus({preventScroll:true})
    else if ($('chooser').open) $('find').focus({preventScroll:true})
    else $('findLabel').focus({preventScroll:true})
  }
}
function chip(token) {
  const active = chosen.includes(token)
  const item = btn('', () => toggle(token))
  item.setAttribute('aria-pressed', String(active))
  item.setAttribute('aria-label', label(token))
  item.title = token
  item.append(el('b',active ? '✓' : '+'), el('span',label(token)))
  item.disabled = !active && chosen.length >= 8
  return item
}
function filterNames() {
  const {names} = session.state
  const q = $('find').value.trim().toLowerCase()
  const valid = names.filter(x => !chosen.includes(x) &&
    (!q || label(x).toLowerCase().includes(q) || x.toLowerCase().includes(q)))
  const page = valid.slice(0, limit)
  const tip = say('已选 ' + chosen.length + '，以下显示 ' + page.length + ' / ' + valid.length +
    ' 个未选匹配项，全表共 ' + names.length + ' 种。', chosen.length + ' selected. Showing ' +
    page.length + ' of ' + valid.length + ' unselected matches, ' + names.length + ' distinct overall.')
  $('count').textContent = tip
  $('available').replaceChildren(...page.map(chip))
  $('more').hidden = page.length >= valid.length
  $('more').textContent = say('再显示 40 项', 'Show 40 more')
}
function renderTable(hits) {
  const table = el('table')
  const thead = table.createTHead()
  const header = thead.insertRow()
  const detailed = chosen.length <= 3
  const visible = detailed ? chosen : [say('满足项数','Covered')]
  header.append(el('th',say('候选行','Row')))
  for (const x of visible) header.append(el('th',detailed ? label(x) : x,'cell'))
  header.append(el('th',say('检查结果','Outcome')))
  const body = table.createTBody()
  const {input, patches, reversed} = session.state
  const originLabels = [say('原旧表','Original old'),say('原新表','Original new')]
  for (const [i, rows] of [input.before, input.after].entries()) {
    const orig = reversed ? 1-i : i
    const simulated = patches?.side === (orig ? 'original_after' : 'original_before')
    const title = (i ? say('目标','Target') : say('来源','Source')) + ' · ' +
      originLabels[orig] + (simulated ? say('的补项副本',' + simulated cells') : '')
    const band = body.insertRow()
    band.className = 'section'
    const span = el('th', title + (rows.length ? '' : say(' · 没有候选行',' · No rows')))
    span.colSpan = visible.length + 2
    band.append(span)
    for (const r of rows) {
      const tr = body.insertRow()
      const th = el('th', r.id)
      th.scope = 'row'
      th.title = r.id
      tr.append(th)
      const items = new Set(r.items)
      const missing = chosen.filter(x => !items.has(x))
      const accepts = hits[i].includes(r.id)
      if (accepts !== !missing.length) throw Error('probe_disagreement')
      if (detailed) {
        for (const x of chosen) {
          const yes = items.has(x)
          const td = el('td', undefined, 'cell ' + (yes?'yes':'no'))
          showCell(td,yes,i,r.id,x)
          tr.append(td)
        }
      } else tr.append(el('td', (chosen.length - missing.length) + ' / ' + chosen.length, 'cell'))
      tr.append(el('td', accepts ? say('整组满足','All present') :
        say('缺 ','Missing ') + missing.map(label).join(' · '), 'result ' + (accepts?'yes':'no')))
    }
  }
  $('matrix').replaceChildren(table)
}
function updateQuery() {
  const {names} = session.state
  const small = names.length <= 8
  selectedKind()
  $('chooser').hidden = small
  $('selected').replaceChildren(...(small ? names : chosen).map(chip))
  if (!small) filterNames()
  $('hint').textContent = small ? say('点名称即可添加或移除。每次至少选一项。','Toggle a name. Select at least one.') :
    say('搜索全表，最多手选 8 项。完整审计始终使用所有标识。','Search all names and select up to 8. The audit still uses all names.')
  const result = $('answer')
  $('clear').disabled = !chosen.length
  const hits = session.match(chosen)
  quickProof(hits)
  if (hits === null) {
    result.className = ''
    result.replaceChildren(el('b',names.length ?
      say('先选择一项，再检查共同去处。','Select at least one item to compare rows.') :
      say('两份清单都没有条目，无法组成非空请求。','Both inventories are empty. There is no nonempty request.')))
    $('matrix').replaceChildren()
    return
  }
  const [source,target] = hits
  const verdict = !source.length && !target.length ? say('两边都没有完整的行','Neither side fits') :
    !source.length ? say('这组要求现在有了去处','A new match for this request') :
    !target.length ? say('这组要求失去了共同去处','This request lost its last match') :
    say('两边都能满足这组要求','Both sides fit this request')
  result.className = target.length ? 'good' : 'bad'
  const text = el('div')
  const rowNames = ids => ids.length ? ids.join(' · ') : say('无','None')
  text.append(el('b',verdict), el('p',say('来源 ','Source ') + rowNames(source) +
    '   →   ' + say('目标 ','Target ') + rowNames(target)))
  result.replaceChildren(el('span',target.length ? '✓' : '×','symbol'),text)
  renderTable(hits)
}
function renderAudit() {
  const {report:r, patches} = session.state
  const [title,tone] = {
    reduced:[say('有失效','Reduced'),'loss'], expanded:[say('有新增','Expanded'),'gain'],
    equivalent:[say('等价','Equivalent'),''], incomparable:[say('有增有减','Both'),'mix']
  }[r.relation]
  $('relation').textContent = title
  $('relation').className = 'pill ' + tone
  const area = $('witness')
  area.replaceChildren()
  for (const [kind,claim] of [['lost',r.lost],['gained',r.gained]]) {
    const div = el('div',undefined,'wit')
    const strip = el('div',undefined,'strip')
    strip.append(el('h3',kind === 'lost' ? say('最短失效请求','Shortest loss') : say('最短新增请求','Shortest gain')))
    if (claim) strip.append(btn(say('检查这组','Inspect'),() => {
      population = 'full'
      setSize(claim.request.length)
      inspectNames(claim.request)
    },'quiet'))
    div.append(strip)
    if (claim) {
      div.append(pills(claim.request))
      div.append(el('p',say('接受行 ','Accepted by ') + claim.origins.join(' · '), 'muted'))
    } else div.append(el('p',say('无','None'), 'muted'))
    area.append(div)
  }
  area.append(el('p',say('每个方向只列一个最短例子。手选条件不会改变全表结果。',
    'One minimum example per direction. Editing your request leaves the full audit unchanged.'),'wit explain'))
  const plan = r.restoration
  const possible = plan.status !== 'no_destination'
  $('edits').textContent = possible ? '+' + plan.additions : '—'
  $('patch').replaceChildren()
  $('apply').disabled = !!patches || !plan.fitsLimits || !plan.additions
  $('apply').textContent = patches ? say('复原后可再次模拟','Reset for a new simulation') :
    !possible ? say('没有目标行','No destination') : !plan.fitsLimits ? say('方案超过限制','Plan exceeds limits') :
    plan.additions ? say('在副本上补齐并复查','Simulate additions and recheck') : say('无需补项','No additions needed')
  $('cost').textContent = !possible ? say('需要先有一个目标行。','At least one target row is required.') :
    say('这是保留全部来源请求所需的最少新增格数。','The fewest new cells that preserve every source request.')
  if (possible) {
    for (const item of plan.placements) {
      if (!item.add.length) continue
      const part = el('div')
      part.append(el('b',item.target + '   +' + item.add.length),pills(item.add.slice(0,10)))
      if (item.add.length > 10) part.append(el('p',say('仅列前 10 项，完整清单见报告。','First 10 shown. See report for all.')))
      $('patch').append(part)
    }
  }
  $('warning').textContent = patches ? say('副本可能改变共同名称和可用组合。交换方向保留副本。复原将重置方向与补项。',
    'The copy may change shared names and available combinations. Reverse keeps it. Reset clears edits and restores original direction.') :
    say('仅比较清单。补项可能引入新组合，不代表有可用软件。','Inventory only. Additions may enable new requests. No installation is implied.')
}
function renderRaw() {
  const { original, input, report, impact } = session.state
  const titles = en ? ['Original input','Working copy','Audit','Experiment','Counts'] :
    ['原始清单','当前比较输入','审计报告','实验导出','统计报告']
  $('rawNav').replaceChildren(...titles.map((text,i)=>{
    const b = btn(text,()=>{rawPage=i;renderRaw()})
    b.setAttribute('aria-pressed',String(i===rawPage))
    return b
  }))
  const rawValue = rawPage===3 ? session.snapshot(chosen) : [original,input,report,null,impact][rawPage]
  $('raw').textContent = pretty(rawValue)
}
function render() {
  const {key, input, patches, reversed, names} = session.state
  const desc = session.labels[key]
  const rawN = [...input.before, ...input.after].reduce((n,r) => n + r.items.length - new Set(r.items).size,0)
  document.documentElement.lang = en ? 'en' : 'zh-CN'
  document.title = say('BatchWitness · 组合兼容性','BatchWitness · Combination audit')
  const story = !patches && !reversed ? {
    first:[['三件工具，少了一种组合。','Three tools. One missing combination.'],
      ['旧表一行就能集齐。新表任意两件都能找到同一行，三件却不行。','One old row fits all three. Every pair still fits a new row, but the trio does not.']],
    'runner-day':[['名字还在，哪些搭配失效了？','Still listed. Still together?'],
      ['只看两边都出现的工具版本，找出哪些搭配再也找不到同一行。','Look for splits among tool versions that still appear on both sides.']],
    'wheel-broad':[['六百多万种三项组合，新增了哪一组？','One new trio in over six million.'],
      ['两边都有同样的包名。比较文件名记录，找出新表里首次能在同一行出现的三件套。','Both inventories list the same package names. Which trio first shares a row under the broader filename tags?']]
  }[key] : null
  const labels = {
    offline:['离线运行','Offline'],language:['English','中文'],open:['自定义清单','Edit input'],
    export:['导出全表实验 ↓','Full experiment ↓'],kicker:['MOONBIT  /  清单兼容性实验','MOONBIT  /  INVENTORY LAB'],
    title:story?.[0] || ['哪些组合能在同一行满足？','Which combinations fit one row?'],
    summary:story?.[1] || ['单项都能找到，不代表能在同一行集齐。选中一组，逐行检查缺了什么。',
      'A request fits only when a single row includes every name. Choose a group to see the gaps.'],
    caseLabel:['选择清单','Choose an input'], flip:['⇄ 交换方向','⇄ Reverse'],reset:['↺ 复原','↺ Reset'],
    startCase:['三件工具','Three tools'],runnerCase:['Ubuntu 双项','Ubuntu pairs'],wheelCase:['Prefect 三项','Prefect trios'],
    question:['试一组条件','Try a request'],clear:['清空选择','Clear'],
    findLabel:['搜索并添加其他名称','Search and add more names'],
    change:patches ? ['全表比较 · 模拟副本','Full comparison · simulation'] : ['全表比较','Full comparison'],
    plan:['保留全部来源请求','Preserve all source requests'],
    rawTitle:['核对原件、当前输入和完整报告','Inspect original, current input and full report'],
    foot:['仅核对独立、可自由组合的非空请求。不会上传清单。','Independent, nonempty requests only. Inventories stay in this page.'],
    credits:['软件许可与示例来源','Licenses and example sources'],
    editTitle:['在本机比较自己的清单','Compare a local manifest'],close:['取消','Cancel'],
    editHelp:['下方为原始清单。载入将另开本地实验，清除模拟和方向。格式为 batchwitness/1 JSON。每侧最多 8 行，每行 0–4,096 项，名称为 1–128 个可见 ASCII 字符，不含空格。此页面不保存输入。',
      'This is the original input. Loading starts a local experiment and resets direction and simulation. Use batchwitness/1 JSON. Up to 8 rows per side and 0–4,096 items per row. Use 1–128 printable ASCII characters without spaces. No persistence.'],
    review:['检查并载入','Validate and load'],acknowledge:['知道了','Dismiss']
  }
  for (const [id,pair] of Object.entries(labels)) $(id).textContent = pair[Number(en)]
  document.querySelectorAll('.stories button').forEach(b=>{
    b.setAttribute('aria-pressed',String(!patches && !reversed && b.dataset.case === key))
  })
  $('hash').textContent = 'MoonBit → JS   /   SHA-256 ' + digest.slice(0,12)
  $('hash').title = digest
  $('find').placeholder = say('按名称搜索…','Search names…')
  const keys = key==='custom' ? [...session.keys, 'custom'] : session.keys
  $('case').replaceChildren(...keys.map(k=>{
    const item = el('option',session.labels[k][Number(en)])
    item.value = k
    return item
  }))
  $('case').value = key
  $('scopeTitle').textContent = desc[Number(en)]
  const provenance = {
    first:['合成示例。每个工具名是一个独立条件。','Synthetic inventory. Each tool name is one independent requirement.'],
    'runner-day':['Ubuntu 镜像文档 · 2026-11-27 · 五个栏目，比较当天更新前后。显示时解码名称，下载保留原标识。','Ubuntu image documents, 27 Nov 2026. Five sections before and after the updates. Downloads keep the encoded names.'],
    'wheel-broad':['Prefect 两份锁文件，按各自版本及 wheel 文件名比较。不验证安装。','Two Prefect locks, using filenames at each lock’s versions. No installation test.']
  }
  $('scopeBody').textContent = (provenance[key]?.[Number(en)] ?? desc[2+Number(en)]) + say(
    ' 共 ' + names.length + ' 种标识，行内重复 ' + rawN + ' 次。',
    ' Distinct tokens: ' + names.length + '. Within-row duplicates: ' + rawN + '.')
  const info = []
  if (cancelled) info.push(say('已取消导入，仍显示并导出上一次成功载入的清单。','Import cancelled. The view and downloads still use the last successful input.'))
  if (lastError) info.push(say('操作未完成。当前视图和导出仍使用上一次成功载入的清单。 ',
    'Operation failed. The view and downloads still use the last successful input. ') + lastError)
  if (reversed) info.push(say('反向比较，原新表 → 原旧表。','Reverse direction, original new → original old.'))
  if (patches) {
    const count = patches.edits.reduce((n,s)=>n+s.add.length,0)
    const old = patches.side === 'original_before'
    const role = old !== reversed ? say('来源','source') : say('目标','target')
    info.push(say('模拟中 · 在'+(old?'原旧表':'原新表')+'的副本上增加了 '+count+' 格（＋）。本次'+role+'是副本，可能产生原表没有的组合。复原后查看原始差异。',
      'Simulation · Added '+count+(count===1?' cell':' cells')+' (+) to a copy of the '+(old?'old':'new')+' table. The simulated '+role+' may allow new combinations. Reset to compare originals.'))
  }
  $('notice').hidden = !info.length
  $('noticeText').textContent = info.join(' ')
  $('acknowledge').hidden = !cancelled && !lastError
  renderImpact()
  renderAudit()
  updateQuery()
  if ($('details').open) renderRaw()
}
function leaveStory() {
  if (!openingStory(location.hash)) return
  // A file: viewer may forbid changes to its address. The experiment still works.
  try { history.replaceState(null, '', location.href.split('#', 1)[0]) } catch {}
}
function act(fn, preserve = null) {
  try { fn(); leaveStory(); resetView(preserve) } catch (error) { showError(error.message) }
}
$('case').onchange = event => act(() => session.choose(event.target.value))
on('language',()=>{ leaveStory(); en = !en; render() })
on('acknowledge',()=>{ lastError = ''; cancelled = false; render() })
on('reset',()=>act(session.reset))
on('flip',()=>act(session.reverse, chosen))
on('clear',()=>{
  chooseNames([])
  if (!$('chooser').hidden) { $('chooser').open = true; $('find').focus() }
})
on('apply',()=>act(session.apply, chosen.length ? chosen : session.state.report.lost?.request))
$('find').oninput = ()=>{ limit=12; filterNames() }
on('more',()=>{limit+=40;filterNames()})
$('details').ontoggle = ()=>{ if ($('details').open) renderRaw() }
on('open',()=>{
  $('invalid').textContent = ''
  const expanded = JSON.stringify(session.state.original, null, 2)
  $('manifest').value = expanded.length > engine.wireBudget() ? JSON.stringify(session.state.original) : expanded
  $('editor').showModal()
  $('manifest').focus()
})
function cancelEditor() {
  const rejected = Boolean($('invalid').textContent)
  $('editor').close()
  if (rejected) { cancelled = true; render() }
}
on('close',cancelEditor)
$('editor').oncancel = event => { event.preventDefault(); cancelEditor() }
on('review',()=>{
  try { session.choose('custom',$('manifest').value) }
  catch (e) {
    $('invalid').textContent = say('输入未通过，未替换当前清单。错误代码 ','Input unchanged. Validation code ') + e.message
    return
  }
  $('invalid').textContent = ''
  $('editor').close()
  leaveStory()
  resetView()
})
function download(counts) {
  if ($('editor').open) return
  const data = pretty(counts ? session.impactSnapshot() : session.snapshot(chosen))
  const url = URL.createObjectURL(new Blob([data],{type:'application/json'}))
  const a = el('a')
  a.href = url
  a.download = 'batchwitness-' + session.state.key + (session.state.patches ? '-simulation' : '') +
    (session.state.reversed ? '-reverse' : '') + (counts ? '-impact' : '') + '.json'
  document.body.append(a)
  a.click()
  a.remove()
  setTimeout(()=>URL.revokeObjectURL(url),30000)
  if (cancelled || lastError) { cancelled = false; lastError = ''; render() }
}
on('export',()=>{
  try { download(false) } catch (error) { showError(error.message) }
})
on('saveImpact',()=>{
  try { download(true) } catch (error) { showError(error.message) }
})
setupImpact()
// Resolve once. Navigating within the document must not overwrite an experiment.
const start = openingStory(location.hash)
if (start) {
  en = start.english
  if (start.key !== session.state.key) session.choose(start.key)
}
resetView()
