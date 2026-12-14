import { useContext, useEffect, useState } from 'react'
import { AdminRole } from './admin-role.js'
import { FilePicker } from './AdminControls.jsx'
import { formatDate } from './admin-date.js'
import { api } from './api.js'
import './home-banners.css'

const surfaces = { both: 'App 与网站', app: '仅 App', web: '仅网站' }
const themes = { ocean: '深海蓝', violet: '暮光紫', forest: '松林绿' }
const languages = { zh: '中文', ko: '韩文', en: '英文' }
const empty = { copy: {}, surface: 'both', theme: 'ocean', sort_order: 0, is_enabled: false }
const seoulField = (value) => value ? new Date(Date.parse(value) + 32400000).toISOString().slice(0, 16) : ''
const apiDate = (value) => value ? `${value}:00+09:00` : null

function status(row) {
  if (!row.is_enabled) return '已停用'
  if (row.ends_at && Date.parse(row.ends_at) <= Date.now()) return '已结束'
  if (row.starts_at && Date.parse(row.starts_at) > Date.now()) return '待上线'
  return '展示中'
}

function BannerEditor({ row, onSaved, onCancel }) {
  const [copy, setCopy] = useState(row.copy)
  const [locale, setLocale] = useState('zh')
  const [theme, setTheme] = useState(row.theme)
  const [path, setPath] = useState(row.target_path ?? '')
  const [file, setFile] = useState(null)
  const [preview, setPreview] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')

  useEffect(() => () => { if (preview) URL.revokeObjectURL(preview) }, [preview])

  function selectImage(event) {
    const next = event.target.files?.[0] ?? null
    setError('')
    if (next?.size > 2 * 1024 * 1024) {
      event.target.setCustomValidity('图片大小不得超过 2 MB。')
      setError('图片大小不得超过 2 MB。')
      setFile(null)
      setPreview('')
      return
    }
    setFile(next)
    setPreview(next ? URL.createObjectURL(next) : '')
  }

  async function save(event) {
    event.preventDefault()
    const values = new FormData(event.currentTarget)
    const form = new FormData()
    form.set('banner', JSON.stringify({ copy, theme, targetPath: path, surface: values.get('surface'),
      sortOrder: Number(values.get('sort')), enabled: values.has('enabled'), startsAt: apiDate(values.get('start')),
      endsAt: apiDate(values.get('end')) }))
    if (file) form.set('image', file)
    setBusy(true)
    setError('')
    try {
      await api.saveHomeBanner(row.id, form)
      await onSaved()
    } catch (failure) {
      setError(failure.message)
    } finally {
      setBusy(false)
    }
  }

  const translation = copy[locale] ?? {}
  const sample = translation.title ? translation : copy.zh ?? {}
  const artwork = preview || (row.id ? api.homeBannerImage(row.id) : '')
  return <form className="banner-editor" onSubmit={save}>
    <h3>{row.id ? '编辑 Banner' : '新建 Banner'}</h3>
    <div className="banner-previews">
      {['网站', 'App'].map((surface) => <div key={surface}>
        <small>{surface}预览</small>
        <div className={`banner-preview banner-preview-${theme}${surface === 'App' ? ' banner-preview-mobile' : ''}`}>
          {artwork && <img src={artwork} alt="" />}
          <div><strong>{sample.title || 'Banner 标题'}</strong>{sample.description && <p>{sample.description}</p>}
            {path && sample.action && <span>{sample.action} →</span>}</div>
        </div>
      </div>)}
    </div>
    <fieldset disabled={busy} className="banner-fields">
      <legend>封面与文案</legend>
      <FilePicker accept="image/jpeg,image/png,image/webp" required={!row.id} onChange={selectImage} />
      <small>建议 1440 × 720，主体放在右半边。上传后居中裁成 2:1，支持 JPEG、PNG、WebP，最多 2 MB。</small>
      <div className="banner-locales" aria-label="文案语言">
        {Object.entries(languages).map(([key, label]) => <button key={key} type="button" className="button secondary" aria-pressed={locale === key} onClick={() => setLocale(key)}>{label}</button>)}
      </div>
      {Object.entries({ title: ['标题', 55], description: ['简介', 100], action: ['按钮文字', 20] }).map(([key, [label, max]]) =>
        <label key={key}>{label}<input value={translation[key] ?? ''} maxLength={max} onChange={(event) => {
          const value = event.target.value
          setCopy((current) => ({ ...current, [locale]: { ...current[locale], [key]: value } }))
        }} /></label>)}
      <label>站内跳转路径（选填）<input value={path} onChange={(event) => setPath(event.target.value)} placeholder="/explore" maxLength={130} /></label>
      <small>中文用于没有单独翻译的语言。跳转支持发现、活动详情、周末指南和活动系列。</small>
    </fieldset>
    <fieldset disabled={busy} className="banner-fields banner-schedule">
      <legend>投放设置（韩国时间）</legend>
      <label>展示端<select name="surface" defaultValue={row.surface}>{Object.entries(surfaces).map(([key, label]) => <option key={key} value={key}>{label}</option>)}</select></label>
      <label>主题<select value={theme} onChange={(event) => setTheme(event.target.value)}>{Object.entries(themes).map(([key, label]) => <option key={key} value={key}>{label}</option>)}</select></label>
      <label>排序（数字越小越靠前）<input type="number" name="sort" min="0" max="9999" defaultValue={row.sort_order} required /></label>
      <label>上线时间<input type="datetime-local" name="start" defaultValue={seoulField(row.starts_at)} /></label>
      <label>下线时间<input type="datetime-local" name="end" defaultValue={seoulField(row.ends_at)} /></label>
      <label className="banner-enabled"><input type="checkbox" name="enabled" defaultChecked={row.is_enabled} /> 启用投放</label>
    </fieldset>
    {error && <p role="alert">{error}</p>}
    <div className="banner-actions"><button className="button secondary" type="button" disabled={busy} onClick={onCancel}>返回列表</button>
      <button className="button primary" type="submit" disabled={busy}>{busy ? '正在保存…' : '保存'}</button></div>
  </form>
}

export default function HomeBanners() {
  const role = useContext(AdminRole)
  const [rows, setRows] = useState(null)
  const [editor, setEditor] = useState(null)
  const [error, setError] = useState('')
  const [revision, setRevision] = useState(0)

  useEffect(() => {
    let active = true
    api.homeBanners().then(({ data }) => {
      if (active) { setRows(data); setError('') }
    }).catch((failure) => { if (active) setError(failure.message) })
    return () => { active = false }
  }, [revision])

  if (editor) return <section className="panel banner-admin"><BannerEditor key={editor.id ?? 'new'} row={editor} onCancel={() => setEditor(null)} onSaved={() => {
    setEditor(null)
    setRevision((value) => value + 1)
  }} /></section>

  return <section className="panel banner-admin">
    <div className="banner-admin-head"><h3>首页 Banner</h3>{role !== 'viewer' && <button className="button primary" onClick={() => setEditor(empty)}>新建 Banner</button>}</div>
    {error && <p role="alert">{error} <button className="button secondary" onClick={() => setRevision((value) => value + 1)}>重试</button></p>}
    {!rows && !error && <p role="status">正在加载…</p>}
    {rows?.length === 0 && <p>暂无 Banner。启用后的内容会显示在对应首页。</p>}
    <div className="banner-admin-list">{rows?.map((row) => <article key={row.id}>
      <img src={api.homeBannerImage(row.id)} alt="" loading="lazy" />
      <div><h4>{row.copy.zh.title}</h4><p>{surfaces[row.surface]} · {status(row)} · 排序 {row.sort_order}</p>
        {(row.starts_at || row.ends_at) && <small>{row.starts_at ? formatDate(row.starts_at) : '立即'} ~ {row.ends_at ? formatDate(row.ends_at) : '长期'}</small>}</div>
      {role !== 'viewer' && <button className="button secondary" onClick={() => setEditor(row)}>编辑</button>}
    </article>)}</div>
  </section>
}
