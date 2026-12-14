import { useContext, useEffect, useState } from 'react'
import { AdminRole } from './admin-role.js'
import { api } from './api.js'

const conditions = { upcoming: '进行中', feedback: '待评价', history: '历史', ended: '活动结束', cancelled: '活动取消', recurring: '重复活动' }
const scopes = { both: '两个 Tab', joined: '我报名的', hosted: '我发布的' }
const blank = { state: 'ended', scope: 'both', name_zh: '', name_ko: '', name_en: '', sort_order: 40, is_enabled: true }

function payload(row, enabled = row.is_enabled) {
  return { state: row.state, scope: row.scope, nameZh: row.name_zh, nameKo: row.name_ko, nameEn: row.name_en,
    sortOrder: row.sort_order, isEnabled: enabled }
}

function FilterEditor({ row, busy, onSave, onCancel }) {
  const [state, setState] = useState(row.state)
  const [scope, setScope] = useState(row.scope)
  function submit(event) {
    event.preventDefault()
    const form = new FormData(event.currentTarget)
    onSave(row.id, payload({ state, scope, name_zh: form.get('name_zh'), name_ko: form.get('name_ko'),
      name_en: form.get('name_en'), sort_order: Number(form.get('sort')), is_enabled: form.has('enabled') }))
  }

  return <form className="form-grid" onSubmit={submit}>
    <h3>{row.id ? '编辑标签' : '新建标签'}</h3>
    <label>筛选条件<select value={state} onChange={(event) => {
      setState(event.target.value)
      if (event.target.value === 'feedback') setScope('joined')
    }}>{Object.entries(conditions).map(([key, title]) => <option key={key} value={key}>{title}</option>)}</select></label>
    <label>显示位置<select value={scope} onChange={(event) => setScope(event.target.value)} disabled={state === 'feedback'}>
      {Object.entries(scopes).map(([key, title]) => <option key={key} value={key}>{title}</option>)}</select></label>
    {Object.entries({ zh: '中文', ko: '韩文', en: '英文' }).map(([key, title]) =>
      <label key={key}>{title}文案<input name={'name_' + key} defaultValue={row['name_' + key]} maxLength={32} required /></label>)}
    <label>排序<input name="sort" type="number" defaultValue={row.sort_order} min={0} max={9999} required /></label>
    <label><input name="enabled" type="checkbox" defaultChecked={row.is_enabled} /> 在 App 显示</label>
    <div className="row-actions"><button className="button secondary" type="button" onClick={onCancel} disabled={busy}>取消</button>
      <button className="button primary" type="submit" disabled={busy}>保存</button></div>
  </form>
}

export default function MyActivityFilters() {
  const role = useContext(AdminRole)
  const [rows, setRows] = useState(null)
  const [revision, setRevision] = useState(0)
  const [editing, setEditing] = useState(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    let active = true
    api.myActivityFilters().then(({ data }) => { if (active) { setRows(data); setError('') } })
      .catch((reason) => { if (active) setError(reason.message) })
    return () => { active = false }
  }, [revision])

  async function save(id, data) {
    setBusy(true)
    setError('')
    try {
      await api.saveMyActivityFilter(id, data)
      setEditing(null)
      setRevision((value) => value + 1)
    } catch (reason) {
      setError(reason.message)
    } finally {
      setBusy(false)
    }
  }

  return <section className="panel">
    <div className="panel-heading"><h3>我的活动 · 筛选标签</h3>
      {role === 'owner' && !editing && <button className="button primary" onClick={() => setEditing(blank)}>新增标签</button>}</div>
    {error && <p role="alert">{error}</p>}
    {editing ? <FilterEditor key={editing.id ?? 'new'} row={editing} busy={busy} onSave={save} onCancel={() => setEditing(null)} /> :
      <div className="table-wrap"><table><thead><tr><th>标签</th><th>条件</th><th>位置</th><th>排序</th><th>状态</th><th>操作</th></tr></thead>
        <tbody>{rows?.map((row) => <tr key={row.id}><td>{row.name_zh}</td><td>{conditions[row.state]}</td><td>{scopes[row.scope]}</td>
          <td>{row.sort_order}</td><td>{row.is_enabled ? '显示中' : '已移除'}</td><td>{role === 'owner' && <div className="row-actions">
            <button className="button secondary" disabled={busy} onClick={() => setEditing(row)}>编辑</button>
            <button className="button secondary" disabled={busy} onClick={() => save(row.id, payload(row, !row.is_enabled))}>{row.is_enabled ? '移除' : '恢复'}</button>
          </div>}</td></tr>)}</tbody></table>{rows === null && !error && <p role="status">正在加载…</p>}</div>}
  </section>
}
