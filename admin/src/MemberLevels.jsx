import { useContext, useEffect, useState } from 'react'
import { AdminRole } from './admin-role.js'
import { useAdminDialog } from './admin-dialog-context'
import { EmojiAssetImage, EmojiAssetSelect } from './EmojiAssets.jsx'
import { FilePicker } from './AdminControls.jsx'
import { api } from './api'

function useLevels() {
  const [resource, setResource] = useState(null)
  const [error, setError] = useState('')
  const load = () => api.memberLevels().then(({ data }) => {
    setResource(data)
    setError('')
  }).catch((reason) => setError(reason.message))
  useEffect(() => { load() }, [])
  return { levels: resource ?? [], loading: resource === null && !error, error, load }
}

function LevelBadge({ level, size = 24 }) {
  const fallbackRank = Math.min(level.level ?? 4, 4)
  return <EmojiAssetImage assetKey={level.badge_key} uploadedUrl={level.badge_url} size={size}
    fallback={`${import.meta.env.BASE_URL}brand/level-${fallbackRank}.webp`} />
}

function LevelEditor({ level, busy, onSave, onCancel }) {
  const [badgeKey, setBadgeKey] = useState(level.badge_key ?? null)
  const [file, setFile] = useState(null)
  const [uploaded, setUploaded] = useState(null)
  const [uploading, setUploading] = useState(false)
  const [uploadError, setUploadError] = useState('')
  const preview = { ...level, badge_key: badgeKey, badge_url: badgeKey === uploaded?.key
    ? uploaded.image_url : badgeKey && badgeKey === level.badge_key ? level.badge_url : null }

  async function uploadBadge() {
    if (!file || uploading || busy) return
    setUploading(true)
    setUploadError('')
    try {
      const id = crypto.randomUUID().replaceAll('-', '')
      const form = new FormData()
      form.set('key', `level-badge-${id}`)
      form.set('emoji', `badge:${id.slice(0, 24)}`)
      form.set('name', `${level.name_zh_cn || '新等级'}徽章`)
      form.set('image', file)
      const { data } = await api.uploadEmojiAsset(form)
      setUploaded(data)
      setBadgeKey(data.key)
      setFile(null)
      window.dispatchEvent(new Event('emoji-assets-changed'))
    } catch (error) {
      setUploadError(error.message)
    } finally {
      setUploading(false)
    }
  }

  function submit(event) {
    event.preventDefault()
    if (uploading || busy) return
    const data = new FormData(event.currentTarget)
    onSave({
      nameZhCn: data.get('zh').trim(),
      nameEnUs: data.get('en').trim(),
      nameKoKr: data.get('ko').trim(),
      badgeKey,
      openLimit: Number(data.get('open')),
      monthlyLimit: Number(data.get('monthly')),
      canCreateSeries: data.has('series'),
      canCreateGroups: data.has('groups'),
      recurringLimit: Number(data.get('recurring')),
    })
  }
  return <form className="form-grid" onSubmit={submit}>
    <h3>{level.level ? `编辑 Lv${level.level}` : '新增会员等级'}</h3>
    <div className="form-grid">
      <label>中文名称<input name="zh" defaultValue={level.name_zh_cn} required maxLength={40} /></label>
      <label>英文名称<input name="en" defaultValue={level.name_en_us} required maxLength={40} /></label>
      <label>韩文名称<input name="ko" defaultValue={level.name_ko_kr} required maxLength={40} /></label>
      <label>同时开放场数<input name="open" type="number" min="0" max="1000" defaultValue={level.open_limit ?? 0} required /></label>
      <label>每 30 天发布场数<input name="monthly" type="number" min="0" max="1000" defaultValue={level.monthly_limit ?? 0} required /></label>
      <label>每个定期计划最多场数<select name="recurring" defaultValue={level.recurring_limit ?? 0}>
        <option value="0">不允许定期活动</option>
        {Array.from({ length: 11 }, (_, index) => <option key={index + 2} value={index + 2}>{index + 2} 场</option>)}
      </select></label>
      <div>
        <label><input type="checkbox" name="series" defaultChecked={level.can_create_series} /> 允许创建活动系列</label>
        <label><input type="checkbox" name="groups" defaultChecked={level.can_create_groups} /> 允许创建活动小组</label>
      </div>
    </div>
    <fieldset className="member-badge-editor" disabled={busy || uploading}>
      <legend>等级徽章</legend>
      <div className="member-badge-previews" aria-label="徽章显示预览">
        <span><LevelBadge level={preview} size={18} /> 名称旁</span>
        <span><LevelBadge level={preview} size={56} /> 个人资料</span>
      </div>
      <label>选用徽章<EmojiAssetSelect value={badgeKey} onChange={setBadgeKey} emptyLabel="使用默认徽章" /></label>
      <div className="member-badge-upload">
        <FilePicker key={uploaded?.key ?? 'initial'} accept="image/png" label="上传等级徽章" buttonText="选择 64×64 PNG" disabled={busy || uploading}
          onChange={(event) => { setFile(event.target.files?.[0] ?? null); setUploadError('') }} />
        <button type="button" className="button secondary" disabled={!file || busy || uploading} onClick={uploadBadge}>
          {uploading ? '正在上传…' : '上传并选用'}
        </button>
      </div>
      {uploadError && <p role="alert">{uploadError}</p>}
      {uploaded && badgeKey === uploaded.key && <p role="status">新徽章已选用，保存等级后生效。</p>}
    </fieldset>
    <p className="muted">发布配额填 0 表示暂停发布。</p>
    <div className="row-actions">
      <button type="submit" className="button primary" disabled={busy || uploading}>保存等级</button>
      <button type="button" className="button secondary" disabled={busy || uploading} onClick={onCancel}>取消</button>
    </div>
  </form>
}

export default function MemberLevels() {
  const role = useContext(AdminRole)
  const dialog = useAdminDialog()
  const { levels, loading, error, load } = useLevels()
  const [editing, setEditing] = useState(null)
  const [busy, setBusy] = useState(false)
  const [notice, setNotice] = useState('')
  const [failed, setFailed] = useState('')

  async function save(input) {
    setBusy(true); setFailed(''); setNotice('')
    try {
      await api.saveMemberLevel(editing.level, input)
      setEditing(null)
      setNotice('等级已保存')
      await load()
    } catch (reason) { setFailed(reason.message) }
    finally { setBusy(false) }
  }

  async function archive(level) {
    if (!await dialog.confirm(`归档「${level.name_zh_cn}」？归档后无法再授予该等级。`)) return
    setBusy(true); setFailed(''); setNotice('')
    try {
      await api.archiveMemberLevel(level.level)
      setNotice('等级已归档')
      await load()
    } catch (reason) { setFailed(reason.message) }
    finally { setBusy(false) }
  }

  return <section className="panel full-panel management-panel">
    <div className="panel-heading">
      <div><h3>会员等级管理</h3><p>内置等级自动计算。自定义等级通过用户详情手动授予。</p></div>
      {role === 'owner' && <button className="button primary" disabled={busy} onClick={() => setEditing({})}>新增等级</button>}
    </div>
    {loading && <p role="status">正在读取等级…</p>}
    {notice && <p role="status">{notice}</p>}
    {failed && <p role="alert">{failed}</p>}
    {error && <p role="alert">{error} <button type="button" onClick={load}>重新读取</button></p>}
    {editing && role === 'owner' && <LevelEditor key={editing.level ?? 'new'} level={editing} busy={busy} onSave={save} onCancel={() => { setEditing(null); setFailed('') }} />}
    <div className="table-wrap management-table">
      <table>
        <thead><tr><th>等级</th><th>来源 / 状态</th><th>同时开放</th><th>30 天发布</th><th>创建权限</th><th>手动授予数</th>{role === 'owner' && <th>操作</th>}</tr></thead>
        <tbody>{levels.map(level => <tr key={level.level}>
          <td><div className="identity"><LevelBadge level={level} /><span><strong>{level.name_zh_cn}</strong><small>Lv{level.level} · {level.name_ko_kr} · {level.name_en_us}</small></span></div></td>
          <td>{level.archived_at ? '已归档' : level.level <= 4 ? '内置自动等级' : '手动授予'}</td>
          <td>{level.open_limit} 场</td>
          <td>{level.monthly_limit} 场</td>
          <td>{[level.can_create_series && '系列', level.can_create_groups && '小组', level.recurring_limit > 0 && `定期活动（${level.recurring_limit} 场）`].filter(Boolean).join(' · ') || '—'}</td>
          <td>{level.grant_count}</td>
          {role === 'owner' && <td>{!level.archived_at && <div className="row-actions">
            <button type="button" disabled={busy} onClick={() => setEditing(level)}>编辑等级与徽章</button>
            {level.level > 4 && <button type="button" disabled={busy || Number(level.grant_count) > 0} onClick={() => archive(level)} title={Number(level.grant_count) > 0 ? '先在用户详情撤回手动授予' : undefined}>归档</button>}
          </div>}</td>}
        </tr>)}</tbody>
      </table>
    </div>
  </section>
}

export function UserMemberLevel({ user, onChanged }) {
  const role = useContext(AdminRole)
  const dialog = useAdminDialog()
  const { levels, loading, error, load } = useLevels()
  const [selected, setSelected] = useState('')
  const [busy, setBusy] = useState(false)
  const [notice, setNotice] = useState(null)
  const candidates = levels.filter(level => !level.archived_at && level.level > user.member_level)
  const name = (rank) => levels.find(level => level.level === rank)?.name_zh_cn ?? `Lv${rank}`

  async function update(level) {
    const reason = await dialog.prompt(level === null ? '请输入撤回手动授予的原因' : `授予「${name(level)}」，请输入原因`)
    if (reason === null) return
    setBusy(true); setNotice(null)
    try {
      await api.updateUserMemberLevel(user.id, { level, reason })
      setSelected('')
      onChanged()
      setNotice({ text: level === null ? '已撤回手动授予' : '已升级会员等级' })
    } catch (error) { setNotice({ text: error.message, failed: true }) }
    finally { setBusy(false) }
  }

  return <section className="panel">
    <div className="section-heading"><h3>会员等级</h3><strong>{user.member_level_name}</strong></div>
    <p>自动等级 {name(user.automatic_level)}{user.granted_level != null && ` · 手动授予 ${name(user.granted_level)}`}</p>
    {notice && <p role={notice.failed ? 'alert' : 'status'}>{notice.text}</p>}
    {role === 'owner' && <>
      {error && <p role="alert">{error} <button type="button" onClick={load}>重试</button></p>}
      {user.status === 'active' && <div className="row-actions">
        <label>升级至 <select value={selected} disabled={busy || loading || !candidates.length} onChange={(event) => setSelected(event.target.value)}>
          <option value="">{loading ? '正在读取等级…' : candidates.length ? '选择更高等级' : '没有更高等级'}</option>
          {candidates.map(level => <option key={level.level} value={level.level}>Lv{level.level} · {level.name_zh_cn}</option>)}
        </select></label>
        <button type="button" disabled={busy || !selected} onClick={() => update(Number(selected))}>授予等级</button>
      </div>}
      {user.granted_level != null && <button type="button" className="button secondary" disabled={busy} onClick={() => update(null)}>撤回手动授予</button>}
    </>}
  </section>
}
