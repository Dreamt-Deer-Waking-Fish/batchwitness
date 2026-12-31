// Mark simulated additions consistently in both orientations and both views.
function showCell(td, yes, side, id, name) {
  const {reversed, patches} = session.state
  const old = reversed ? side === 1 : side === 0
  const added = patches?.side === (old ? 'original_before' : 'original_after') &&
    patches.edits.some(e => e.target === id && e.add.includes(name))
  const mark = el('span',added ? '+' : yes ? '✓' : '−')
  mark.setAttribute('aria-hidden','true')
  td.append(mark)
  const value = added ? say('模拟补入','Simulated addition') :
    yes ? say('有','Listed') : say('缺','Missing')
  td.classList.toggle('simulated',added)
  td.append(el('small',value,'sr'))
  if (added) td.title = value
}

// A compact view of the same selection. Only the MoonBit bridge decides
// which rows match. Each cell below describes literal membership.
let proofView
function quickProof(hits) {
  const area = $('quickProof')
  if (session.state.key !== 'first') {
    proofView = null
    area.replaceChildren()
    if (!hits) {
      area.append(el('span',say('可在下方自由检查一组条件。','Choose a request below to inspect the rows.'),'muted'))
      return
    }
    const jump = btn('',focusQuery,'jump')
    const rows = n => en ? n + (n === 1 ? ' row' : ' rows') : n+' 行'
    jump.append(el('span',say('正在检查 · ','Inspecting · ') + chosen.length +
      say(' 项',chosen.length === 1 ? ' item' : ' items')))
    jump.append(el('b',chosen.map(label).join(' + ')))
    jump.append(el('small',say('来源 ','Source ') + rows(hits[0].length) +
      say('  →  目标 ','  →  Target ') + rows(hits[1].length) +
      say(' · 看证据 ↘',' · Inspect ↘')))
    area.append(jump)
    return
  }
  // Keep the actual focused control and table in place across toggles.
  if (proofView?.state !== session.state || proofView.en !== en) {
    proofView = buildProof(area)
  }
  proofView.update(hits)
}

function buildProof(area) {
  const {input, names} = session.state
  const rows = [input.before, input.after]
  const caption = el('div', undefined, 'proofTop')
  const status = el('b')
  caption.append(el('span',say('点工具名，观察目标行','Toggle a tool')), status)
  const matrix = el('table',undefined,'mini')
  matrix.setAttribute('aria-label',say('点击工具名可切换选中状态。逐列显示来源行和目标行。','Toggle a tool. Columns represent source and target rows.'))
  const first = el('colgroup')
  first.className = 'nameCol'
  matrix.append(first)
  for (const side of rows) {
    const group = el('colgroup')
    group.span = side.length
    matrix.append(group)
  }
  const head = matrix.createTHead()
  const groups = head.insertRow()
  const corner = el('th',undefined,'tally')
  corner.scope = 'col'
  corner.rowSpan = 2
  groups.append(corner)
  const header = head.insertRow()
  const columns = []
  for (const [i, side] of rows.entries()) {
    const group = el('th',i ? say('目标','Target') : say('来源','Source'),'rowGroup')
    group.scope = 'colgroup'
    group.colSpan = side.length
    groups.append(group)
    for (const [j, row] of side.entries()) {
      const cell = el('th',row.id)
      cell.scope = 'col'
      cell.classList.toggle('divide',i === 1 && j === 0)
      columns.push([cell,i,row.id])
      header.append(cell)
    }
  }
  const body = matrix.createTBody()
  const controls = []
  for (const name of names) {
    const tr = body.insertRow()
    const th = el('th')
    th.scope = 'row'
    const toggleName = btn(name,()=>toggle(name,true))
    toggleName.title = name
    controls.push([tr,toggleName,name])
    th.append(toggleName)
    tr.append(th)
    for (const [i, side] of rows.entries()) {
      for (const [j, row] of side.entries()) {
        const yes = row.items.includes(name)
        const td = el('td',undefined,(yes?'present':'absent')+(i === 1 && j === 0?' divide':''))
        showCell(td,yes,i,row.id,name)
        tr.append(td)
      }
    }
  }
  area.replaceChildren(caption,matrix)
  function update(hits) {
    // The persistent #answer live region already announces both sides.
    status.textContent = hits ? say('目标行 ','Target ') + (hits[1].join(' · ') || say('无','None')) :
      say('先选一件','Choose a tool')
    status.className = !hits ? '' : hits[1].length ? 'pass' : 'miss'
    const tally = chosen.length+' / '+names.length
    corner.textContent = say('已选 '+tally,tally+' selected')
    for (const [cell,i,id] of columns) {
      const matched = !!hits?.[i].includes(id)
      cell.classList.toggle('match',matched)
      cell.setAttribute('aria-label',(i ? say('目标行 ','Target ') : say('来源行 ','Source ')) +
        id + (matched ? say('，整组满足',', all present') : ''))
    }
    for (const [tr,button,name] of controls) {
      const selected = chosen.includes(name)
      tr.classList.toggle('omitted',!selected)
      button.setAttribute('aria-pressed',String(selected))
    }
  }
  return {state:session.state,en,update}
}
