// UI controls are a lens on one cached report. They never alter the manifest,
// the CLI loss policy, the restoration plan or a manually selected request.
let population = 'full'
let width = 1
let exampleSource = null
const grouped = n => String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ',')
const current = () => session.state.impact[population]
const sameList = (a, b) => Array.isArray(b) && a.length === b.length && a.every((x, i) => x === b[i])

function beginExample() {
  const {key} = session.state
  population = key === 'runner-day' ? 'retained' : 'full'
  const {lost, gained} = current()
  const study = (key === 'wheel-broad' && gained ? gained.request : lost?.request || gained?.request) || []
  width = study.length || 1
  exampleSource = study.length ? population : null
  return study.slice()
}

function setSize(value) {
  width = value
  renderImpact()
  selectedKind()
}

function renderImpact() {
  const {impact} = session.state
  const data = current()
  const {s,old,next,lostShare,gainedShare} = sizeSummary(data,width)
  const shared = population === 'retained'
  const labels = {
    impactHeading:['组合变化','Impact'],
    fullSet:['全部名称','All names'],
    onlyShared:['双方共有','Shared names'],
    sizeLabel:['每组项数','Group size'],
    possibleLabel:[width+' 项组合总数', 'All groups of '+width],
    fromLabel:['来源可用','Source fits'],
    toLabel:['目标可用','Target fits'],
    keptLabel:['保留','Kept'],keptSub:['两边都支持','Both sides'],
    lostLabel:['失效','Lost'],gainedLabel:['新增','Gained'],
    neitherLabel:['均不支持','Neither'],neitherSub:['都无法满足','No match'],
    saveImpact:['下载两个范围的统计 ↓','Both scopes · JSON ↓'],
    totalTitle:['所有项数合计 · 至少一边支持','Totals for groups supported on either side'],
    totalHelp:['当前范围内的非空组合，每组只计一次，包括超过 8 项的组合。不计两边都不支持的组合。点击数字可选中完整数值。','Distinct nonempty groups in this scope, including groups larger than eight. Excludes groups that neither side supports. Select a number to copy it.'],
    backSize:['回到统计 ↑','Back to counts ↑']
  }
  for (const [id, pair] of Object.entries(labels)) $(id).textContent = pair[Number(en)]
  for (const [id, key] of [['fullSet','full'], ['onlyShared','retained']]) {
    const b = $(id)
    b.setAttribute('aria-pressed',String(key === population))
    b.append(el('span',grouped(impact[key].names)))
  }
  document.querySelectorAll('#sizes button').forEach((b,i) => {
    const row = data.bySize[i]
    const n = i + 1
    b.setAttribute('aria-pressed',String(n === width))
    b.classList.toggle('hasLoss',row.lost !== '0')
    b.classList.toggle('hasGain',row.gained !== '0')
    b.classList.toggle('impossible',row.possible === '0')
    b.title = say(n+' 项 · 失效 '+grouped(row.lost)+'，新增 '+grouped(row.gained),
      'Size '+n+' · '+grouped(row.lost)+' lost, '+grouped(row.gained)+' gained')
    b.setAttribute('aria-label', b.title)
  })
  const show = (id, n) => {
    const element = $(id)
    element.textContent = grouped(n)
    element.classList.toggle('dense', n.length > 6)
    element.classList.toggle('long', n.length > 12)
  }
  show('possible',s.possible)
  show('fromCount',old)
  show('toCount',next)
  for (const key of ['kept','lost','gained','neither']) show(key+'Count',s[key])
  for (const [id, example, share, sub, desc] of [
    ['showLost',s.lostExample,lostShare,'lostSub',say('占来源','of source')],
    ['showGained',s.gainedExample,gainedShare,'gainedSub',say('占目标','of target')]
  ]) {
    $(id).disabled = !example
    $(sub).textContent = !share ? (id === 'showLost' ? say('来源为零','No source matches') : say('目标为零','No target matches')) :
      en ? share + ' ' + desc : desc + ' ' + share
    $(id).querySelector('.inspect')?.remove()
    if (example) $(id).append(el('span',say('查看一组 ↘','Inspect ↘'),'inspect'))
  }
  $('impactNote').textContent = !data.names ?
    (shared ? say('两边没有共同名称。切回全部名称查看变化。','No shared names. Switch to All names for changes.') :
      say('清单中没有名称。','There are no names in these lists.')) :
    s.possible === '0' ? say('当前只有 '+data.names+' 个名称，无法组成 '+width+' 项。','Only '+data.names+' names in this scope. A group of '+width+' is impossible.') :
    shared ? say('仅统计两边都有的名称。下方最短见证与补项仍按全表计算。','Shared names only. The audit and repair below still use all names.') :
    say('每组只计一次。失效率按来源可用数算，新增率按目标可用数算。','Distinct groups. Losses use the source count, gains use the target count.')
  const total = $('totalValues')
  total.replaceChildren()
  for (const key of ['kept','lost','gained']) {
    total.append(el('dt',$(key+'Label').textContent), el('dd',data.totals[key]))
  }
  $('impactLive').textContent = [$(shared ? 'onlyShared' : 'fullSet').innerText,
    $('possibleLabel').textContent+' '+grouped(s.possible),
    ...['kept','lost','gained','neither'].map(k=>$(k+'Label').textContent+' '+grouped(s[k]))].join(', ')
}

function selectedKind() {
  // Scope and size may have changed since this example was selected.
  const record = session.state.impact[exampleSource]
  const s = record?.bySize[chosen.length - 1]
  const match = s && ['lost','gained'].find(k => sameList(chosen,s[k+'Example']))
  const tag = $('selectedKind')
  if (match) {
    const shortest = record[match].request.length === chosen.length
    const loss = match === 'lost'
    tag.textContent = (exampleSource === 'full' ? say('全部名称','All names') : say('双方共有','Shared names')) +
      ' · ' + (shortest ? (loss ? say('最短失效','Shortest loss') : say('最短新增','Shortest gain')) :
        (loss ? say('失效样本','Sample loss') : say('新增样本','Sample gain'))) +
      ' · ' + chosen.length + say(' 项',chosen.length === 1 ? ' item' : ' items')
  } else if (exampleSource === 'replay' && chosen.length) {
    tag.textContent = say('复查上次选中的组合 · 已按当前方向和清单重新计算。','Previous selection, rechecked on the current tables and direction.')
  } else {
    tag.textContent = say('自由选择 · 按当前清单逐行检查，独立于上方的统计范围和项数。',
      'Free selection · Checks both tables independently of the scope and size above.')
  }
}

function inspectNames(names) {
  if (!names) return
  $('chooser').open = false
  chooseNames(names, population)
  focusQuery()
}

function focusQuery() {
  $('query').focus({preventScroll:true})
  $('query').scrollIntoView({block:'start'})
}

function setupImpact() {
  for (let k = 1; k <= 8; k++) {
    const b = btn(String(k), () => setSize(k))
    b.onkeydown = event => {
      const next = {ArrowLeft:Math.max(1,k-1),ArrowRight:Math.min(8,k+1),Home:1,End:8}[event.key]
      if (!Number.isInteger(next)) return
      event.preventDefault()
      setSize(next)
      $('sizes').children[next-1].focus()
    }
    $('sizes').append(b)
  }
  on('backSize',()=>{ $('impact').scrollIntoView({block:'start'}); $('sizes').children[width-1].focus({preventScroll:true}) })
  on('showLost',()=>inspectNames(current().bySize[width-1].lostExample))
  on('showGained',()=>inspectNames(current().bySize[width-1].gainedExample))
  for (const [id, key] of [['fullSet','full'],['onlyShared','retained']]) {
    on(id,()=>{population = key; setSize(width)})
  }
  for (const story of document.querySelectorAll('.stories button')) {
    story.onclick = () => act(() => session.choose(story.dataset.case))
  }
}
