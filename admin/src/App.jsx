import WebGuides from './WebGuides.jsx'
import MemberLevels, { UserMemberLevel } from './MemberLevels.jsx'
import HomeBanners from './HomeBanners.jsx'
import MyActivityFilters from './MyActivityFilters.jsx'
import ActivitySeries from './ActivitySeries.jsx'
import ContentFilterPage from './ContentFilterPage.jsx'
import AdminNavIcon from './AdminNavIcon.jsx'
import CategoryCoverEditor, { CategoryCoverPreview } from './CategoryCoverEditor.jsx'
import { FilePicker } from './AdminControls.jsx'
import { useAdminDialog } from './admin-dialog-context'
import { EmojiIcon, EmojiAssetManager, EmojiAssetSelect } from './EmojiAssets.jsx'
import { Fragment, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { API_BASE, api, mediaUrl } from './api'
import { ListPager, PagedItems } from './ListPager.jsx'
import { DateRangeFilter, ListSortOptions, LocalListTools, SortHeader } from './AdminListFilters.jsx'
import { inDateRange, matchesListSearch, orderedRows, useListOrder } from './admin-list-model.js'
import { formatDate } from './admin-date.js'
import './App.css'
import './preview-theme.css'

const navigation = [
  { id: 'dashboard', label: '运营概览' },
  { id: 'users', label: '用户管理' },
  { id: 'events', label: '活动管理' },
  { id: 'web-guides', label: '周末指南' },
  { id: 'home-banners', label: '首页 Banner' },
  { id: 'activity-series', label: '活动系列' },
  { id: 'messages', label: '消息管理' },
  { id: 'reports', label: '举报治理' },
  { id: 'content-filter', label: '敏感词管理' },
  { id: 'suggestions', label: '用户建议' },
  { id: 'categories', label: '分类配置' },
  { id: 'member-levels', label: '会员等级' },
  { id: 'my-activity-filters', label: 'App 活动筛选标签' },
  { id: 'regions', label: '地区管理' },
  { id: 'emoji-assets', label: '图标素材' },
  { id: 'avatars', label: '系统头像' },
  { id: 'audit', label: '审计日志' },
  { id: 'event-log', label: '事件日志' },
  { id: 'settings', label: '功能开关' },
]

const statusText = {
  active: '正常',
  pending: '待处理',
  pending_review: '待审核',
  suspended: '已暂停',
  banned: '已封禁',
  draft: '草稿',
  published: '已发布',
  full: '已满员',
  hidden: '已隐藏',
  cancelled: '已取消',
  completed: '已完成',
  submitted: '新举报',
  triaged: '已分诊',
  investigating: '调查中',
  resolved: '已解决',
  dismissed: '已驳回',
  appealed: '申诉中',
  open: '待响应',
  contacted: '已联系',
  acknowledged: '已确认',
  false_alarm: '误报',
  scheduled: '已排期',
  approved: '已通过',
  attended: '已签到',
  applied: '待审核',
  rejected: '已拒绝',
  withdrawn: '已退出',
  waitlisted: '候补中',
  visible: '正常',
  recalled: '已撤回',
}

function UserAvatar({ user, large = false }) {
  const [failedUrl, setFailedUrl] = useState('')
  const imageUrl = user.avatarImageUrl ? mediaUrl(user.avatarImageUrl) : ''

  return (
    <span className={`avatar${large ? ' avatar-large' : ''}`}>
      {imageUrl && failedUrl !== imageUrl
        ? <img src={imageUrl} alt="" onError={() => setFailedUrl(imageUrl)} />
        : (user.nickname ?? '慕').slice(0, 1)}
    </span>
  )
}

const compactNumber = (value) =>
  new Intl.NumberFormat('zh-CN', { notation: 'compact' }).format(Number(value ?? 0))

function useResource(loader, dependencies = []) {
  const [state, setState] = useState({ data: null, loading: true, error: '' })
  const requestId = useRef(0)
  const load = useCallback(async (keepData = false) => {
    const id = ++requestId.current
    setState((current) => ({ data: keepData ? current.data : null, loading: true, error: '' }))
    try {
      const response = await loader()
      if (id === requestId.current) setState({ data: response, loading: false, error: '' })
    } catch (error) {
      if (id === requestId.current) setState((current) => ({ ...current, loading: false, error: error.message }))
    }
  // The dependency list is supplied by each resource page.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, dependencies)
  useEffect(() => {
    load()
    return () => { requestId.current += 1 }
  }, [load])
  const reload = useCallback(() => load(true), [load])
  return { ...state, reload }
}

function Status({ value }) {
  return <span className={`status status-${value}`}>{statusText[value] ?? value ?? '未知'}</span>
}

function useListDetail() {
  const [selectedId, setSelected] = useState(null)
  const saved = useRef(null)
  const setSelectedId = (id) => {
    if (id && !selectedId) {
      const table = document.querySelector('.management-table')
      saved.current = { top: window.scrollY, tableTop: table?.scrollTop, tableLeft: table?.scrollLeft }
    }
    setSelected(id)
  }
  useLayoutEffect(() => {
    if (selectedId || !saved.current) return
    const { top, tableTop, tableLeft } = saved.current
    saved.current = null
    document.querySelector('.management-table')?.scrollTo({ top: tableTop, left: tableLeft, behavior: 'instant' })
    window.scrollTo({ top, behavior: 'instant' })
  }, [selectedId])
  return [selectedId, setSelectedId]
}

function usePagedResource(loader, filters) {
  const size = 25
  const key = JSON.stringify(filters)
  const [position, setPosition] = useState({ key, page: 1 })
  const page = position.key === key ? position.page : 1
  const resource = useResource(() => loader({ ...filters, limit: size, offset: (page - 1) * size }), [loader, key, page])
  return {
    resource,
    pager: {
      page, size, total: Number(resource.data?.meta?.total ?? 0), loading: resource.loading,
      onPage: (next) => setPosition({ key, page: next }),
    },
  }
}

function PageState({ data, loading, error, empty, onRetry, children }) {
  if (loading && !data) {
    return <div className="page-state"><span className="spinner" /><p>正在读取业务数据…</p></div>
  }
  if (error && !data) {
    return (
      <div className="page-state error-state">
        <strong>暂时无法连接 REST API</strong>
        <p>{error}</p>
        <code>{API_BASE}</code>
        <button className="button secondary" onClick={onRetry}>重新连接</button>
      </div>
    )
  }
  return <>
    {empty ? <div className="page-state"><span className="empty-icon">○</span><strong>暂无数据</strong><p>符合当前条件的记录会显示在这里。</p></div> : children}
    {error && <div role="alert" className="page-state error-state"><p>{error}</p><button className="button secondary" onClick={onRetry}>重试更新</button></div>}
  </>
}

function FilterBar({ search, setSearch, placeholder, children }) {
  return (
    <div className="filter-bar">
      <label className="search-box">
        <span>⌕</span>
        <input value={search} onChange={(event) => setSearch(event.target.value)} placeholder={placeholder} />
      </label>
      {children}
    </div>
  )
}

function Dashboard() {
  const resource = useResource(api.dashboard, [])
  const payload = resource.data?.data
  const metrics = payload?.metrics ?? {}
  const cards = [
    { label: '累计用户', value: metrics.total_users, note: `近 7 日 +${metrics.new_users_7d ?? 0}`, accent: 'green' },
    { label: '在架活动', value: metrics.active_events, note: `累计 ${metrics.total_events ?? 0} 场`, accent: 'amber' },
    { label: '待处理举报', value: metrics.open_reports, note: '按优先级处置', accent: 'red' },
  ]
  const trend = payload?.trend ?? []
  const maxTrend = Math.max(1, ...trend.map((item) => Number(item.users) + Number(item.applications)))

  return (
    <PageState {...resource} onRetry={resource.reload}>
      <div className="stats-grid">
        {cards.map((card) => (
          <article className={`stat-card accent-${card.accent}`} key={card.label}>
            <div className="stat-head"><span>{card.label}</span><i /></div>
            <strong>{compactNumber(card.value)}</strong>
            <small>{card.note}</small>
          </article>
        ))}
      </div>
      <div className="dashboard-grid">
        <section className="panel trend-panel">
          <div className="panel-heading">
            <div><span className="kicker">7 日趋势</span><h3>社区增长与报名</h3></div>
            <div className="legend"><span><i className="green-dot" />用户</span><span><i className="amber-dot" />报名</span></div>
          </div>
          <div className="trend-chart">
            {trend.map((item) => (
              <div className="trend-day" key={item.day}>
                <div className="bars">
                  <i className="user-bar" style={{ height: `${Math.max(4, Number(item.users) / maxTrend * 100)}%` }} />
                  <i className="join-bar" style={{ height: `${Math.max(4, Number(item.applications) / maxTrend * 100)}%` }} />
                </div>
                <time dateTime={item.day}>{formatDate(item.day, { precision: 'date' })}</time>
              </div>
            ))}
          </div>
        </section>
        <section className="panel pulse-panel">
          <div className="panel-heading"><div><span className="kicker">实时脉搏</span><h3>过去 24 小时</h3></div></div>
          <div className="pulse-number">{compactNumber(metrics.messages_24h)}</div>
          <p>条站内消息</p>
          <div className="pulse-row"><span>累计签到</span><strong>{compactNumber(metrics.total_checkins)}</strong></div>
          <div className="pulse-row"><span>系统状态</span><strong className="healthy">运行正常</strong></div>
        </section>
      </div>
      <div className="dashboard-grid equal">
        <section className="panel">
          <div className="panel-heading"><div><span className="kicker">活动供给</span><h3>最新创建</h3></div></div>
          <div className="compact-list">
            {(payload?.recentEvents ?? []).map((event) => (
              <div className="compact-row" key={event.id}>
                <span className="event-symbol">◇</span>
                <div><strong>{event.title}</strong><small>{event.organizer_name ?? '未完善资料'} · {formatDate(event.starts_at)}</small></div>
                <Status value={event.status} />
              </div>
            ))}
            {!payload?.recentEvents?.length && <p className="inline-empty">暂无活动</p>}
          </div>
        </section>
        <section className="panel">
          <div className="panel-heading"><div><span className="kicker">治理队列</span><h3>优先举报</h3></div></div>
          <div className="compact-list">
            {(payload?.priorityReports ?? []).map((report) => (
              <div className="compact-row" key={report.id}>
                <span className={`priority priority-${report.priority}`}>P{report.priority}</span>
                <div><strong>{report.category_code}</strong><small>{report.reporter_name ?? '匿名用户'} · {formatDate(report.created_at)}</small></div>
                <Status value={report.status} />
              </div>
            ))}
            {!payload?.priorityReports?.length && <p className="inline-empty">举报队列为空</p>}
          </div>
        </section>
      </div>
    </PageState>
  )
}

function DetailHeader({ kicker, title, subtitle, status, onBack, actions }) {
  return (
    <div className="detail-header">
      <button className="back-button" onClick={onBack}><span>←</span> 返回列表</button>
      <div className="detail-title-row">
        <div>
          <span className="kicker">{kicker}</span>
          <div className="detail-title"><h2>{title}</h2>{status && <Status value={status} />}</div>
          {subtitle && <p>{subtitle}</p>}
        </div>
        {actions && <div className="detail-actions">{actions}</div>}
      </div>
    </div>
  )
}

function MetricCard({ label, value, note, tone = 'green' }) {
  return (
    <article className={`detail-metric tone-${tone}`}>
      <span>{label}</span>
      <strong>{value ?? '—'}</strong>
      {note && <small>{note}</small>}
    </article>
  )
}

function Field({ label, value, wide = false }) {
  return <div className={wide ? 'detail-field wide' : 'detail-field'}><dt>{label}</dt><dd>{value || '—'}</dd></div>
}

function UserDetail({ id, onBack }) {
  const dialog = useAdminDialog()
  const [notice, setNotice] = useState('')
  const resource = useResource(() => api.user(id), [id])
  const payload = resource.data?.data
  const user = payload?.user

  const changeStatus = async (nextStatus) => {
    const reason = await dialog.prompt(`将「${user.nickname ?? user.id}」设为${statusText[nextStatus]}，请输入原因：`)
    if (reason === null) return
    try {
      await api.updateUserStatus(user.id, { status: nextStatus, reason, actorUserId: null })
      setNotice('用户状态已更新并写入审计日志')
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }

  return (
    <PageState {...resource} onRetry={resource.reload}>
      {user && <div className="detail-page">
        <DetailHeader
          kicker="User profile"
          title={user.nickname ?? '未设置昵称'}
          subtitle={`用户 ID · ${user.id}`}
          status={user.status}
          onBack={onBack}
          actions={<>
            {user.status !== 'active' && <button className="button secondary" onClick={() => changeStatus('active')}>恢复账号</button>}
            {user.status !== 'suspended' && <button className="button ghost" onClick={() => changeStatus('suspended')}>暂停账号</button>}
            {user.status !== 'banned' && <button className="button danger-button" onClick={() => changeStatus('banned')}>封禁账号</button>}
          </>}
        />
        {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
        <div className="detail-metrics">
          <MetricCard label="信誉分" value={Number(user.trust_score ?? 0).toFixed(1)} note={`${user.review_count ?? 0} 次评价`} />
          <MetricCard label="收到喜欢" value={<><EmojiIcon emoji="❤" /> {user.like_count ?? 0}</>} note="来自共同活动参与者" tone="rose" />
          <MetricCard label="参与活动" value={user.attended_count ?? 0} note={`组织 ${user.organized_count ?? 0} 场`} tone="blue" />
          <MetricCard label="被举报" value={payload.reports?.length ?? 0} note={`爽约 ${user.no_show_count ?? 0} 次`} tone="amber" />
        </div>
        <div className="detail-layout">
          <section className="panel detail-main-card">
            <div className="profile-hero">
              <UserAvatar user={user} large />
              <div><span className="eyebrow">账号资料</span><h3>{user.nickname ?? '未设置昵称'}</h3><p>{user.bio || '该用户暂未填写个人简介。'}</p></div>
            </div>
            <dl className="detail-fields">
              <Field label="账号角色" value={user.role === 'organizer' ? '组织者' : user.role === 'admin' ? '管理员' : '普通用户'} />
              <Field label="界面语言" value={user.locale} />
              <Field label="所在地区" value={[user.city_code, user.district_code].filter(Boolean).join(' · ')} />
              <Field label="职业" value={user.occupation} />
              <Field label="性别" value={user.gender} />
              <Field label="到韩年份" value={user.arrival_year} />
              <Field label="注册时间" value={formatDate(user.created_at)} />
              <Field label="最后登录" value={formatDate(user.last_login_at)} />
              <Field label="语言" value={Array.isArray(user.languages) ? user.languages.join('、') : user.languages} wide />
            </dl>
            {!!payload.positiveTags?.length && <div className="tag-section"><span className="eyebrow">常见正向反馈</span><div className="tag-cloud">{payload.positiveTags.map((tag) => <span key={tag.tag_code}><EmojiIcon emoji="❤" size={16} /> {tag.tag_code}<b>{tag.count}</b></span>)}</div></div>}
          </section>
          <aside className="detail-side-stack">
            <UserMemberLevel user={user} onChanged={resource.reload} />
            <section className="panel"><div className="section-heading"><div><span className="kicker">Activity history</span><h3>最近活动</h3></div><span>{payload.events?.length ?? 0}</span></div>
              <div className="detail-list">{payload.events?.map((event) => <div className="detail-list-row" key={event.id}><div><strong>{event.title}</strong><small>{event.member_role === 'organizer' ? '组织者' : '参与者'} · {formatDate(event.created_at)}</small></div><Status value={event.event_status} /></div>)}{!payload.events?.length && <p className="inline-empty">暂无活动记录</p>}</div>
            </section>
            <section className="panel"><div className="section-heading"><div><span className="kicker">Trust signals</span><h3>举报记录</h3></div><span>{payload.reports?.length ?? 0}</span></div>
              <div className="detail-list">{payload.reports?.map((report) => <div className="detail-list-row report-row" key={report.id}><div><strong>{report.category_code}</strong><small>{report.description || '无补充说明'} · {formatDate(report.created_at)}</small></div><Status value={report.status} /></div>)}{!payload.reports?.length && <p className="inline-empty">没有举报记录</p>}</div>
            </section>
          </aside>
        </div>
      </div>}
    </PageState>
  )
}

function Users() {
  const [order, setOrder] = useListOrder()
  const [dates, setDates] = useState({})
  const dialog = useAdminDialog()
  const [search, setSearch] = useState('')
  const [status, setStatus] = useState('')
  const [role, setRole] = useState('')
  const [selectedId, setSelectedId] = useListDetail()
  const [notice, setNotice] = useState('')
  const { resource, pager } = usePagedResource(api.users, { q: search, status, role, ...order, ...dates })
  const rows = resource.data?.data ?? []

  if (selectedId) return <UserDetail id={selectedId} onBack={() => { setSelectedId(null); resource.reload() }} />

  const changeStatus = async (user, nextStatus) => {
    const reason = await dialog.prompt(`将「${user.nickname ?? user.id}」设为${statusText[nextStatus]}，请输入原因：`)
    if (reason === null) return
    try {
      await api.updateUserStatus(user.id, { status: nextStatus, reason, actorUserId: null })
      setNotice('用户状态已更新并写入审计日志')
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }

  return (
    <section className="panel full-panel management-panel">
      <div className="panel-heading management-heading">
        <div><span className="kicker">Identity & trust</span><h3>用户管理</h3><p>查看账号资料、参与履历、正向反馈和安全治理信号</p></div>
        <span className="count-badge">{resource.data?.meta?.total ?? 0} 位用户</span>
      </div>
      {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
      <FilterBar search={search} setSearch={setSearch} placeholder="搜索昵称、用户 UUID 或中英韩地区">
        <select value={role} onChange={(event) => setRole(event.target.value)}><option value="">全部身份</option><option value="member">普通用户</option><option value="organizer">组织者</option><option value="admin">管理员</option></select>
        <select value={status} onChange={(event) => setStatus(event.target.value)}><option value="">全部状态</option><option value="active">正常</option><option value="suspended">暂停</option><option value="banned">封禁</option></select>
      </FilterBar>
      <DateRangeFilter label="注册日期" value={dates} onApply={setDates} />
      <PageState {...resource} empty={!rows.length} onRetry={resource.reload}>
        <div className="table-wrap management-table">
          <table>
            <thead><tr><SortHeader field="name" order={order} onSort={setOrder}>用户</SortHeader><SortHeader field="region" order={order} onSort={setOrder}>地区 / 身份</SortHeader><SortHeader field="trust" order={order} onSort={setOrder}>信誉</SortHeader><SortHeader field="attendance" order={order} onSort={setOrder}>活动记录</SortHeader><SortHeader field="reports" order={order} onSort={setOrder}>安全信号</SortHeader><SortHeader field="status" order={order} onSort={setOrder}>状态</SortHeader><SortHeader field="date" order={order} onSort={setOrder}>注册时间</SortHeader><th>操作</th></tr></thead>
            <tbody>{rows.map((user) => (
              <tr key={user.id} className="clickable-row" onDoubleClick={() => setSelectedId(user.id)}>
                <td><button type="button" className="detail-name-link identity" onClick={() => setSelectedId(user.id)} aria-label={`查看用户 ${user.nickname ?? user.id} 的详情`}><UserAvatar user={user} /><span><strong>{user.nickname ?? '未设置昵称'}</strong><small>{user.member_level_name ?? user.id}</small></span></button></td>
                <td><strong>{user.city_code || '地区未设置'}{user.district_code ? ` · ${user.district_code}` : ''}</strong><small className="block-note">{user.role === 'organizer' ? '组织者' : user.role === 'admin' ? '管理员' : '普通用户'}</small></td>
                <td><strong>{Number(user.trust_score).toFixed(1)}</strong><small className="cell-note"> / 5.0</small></td>
                <td><strong>{user.attended_count}</strong><small className="block-note">参加 · {user.no_show_count} 爽约</small></td>
                <td><span className={Number(user.report_count) ? 'signal-count danger-text' : 'signal-count'}>{user.report_count}</span><small className="cell-note"> 条举报</small></td>
                <td><Status value={user.status} /></td>
                <td>{formatDate(user.created_at)}</td>
                <td><div className="row-actions"><button className="view-button" onClick={() => setSelectedId(user.id)}>查看详情</button>{user.status !== 'suspended' && <button onClick={() => changeStatus(user, 'suspended')}>暂停</button>}{user.status !== 'active' && <button onClick={() => changeStatus(user, 'active')}>恢复</button>}</div></td>
              </tr>
            ))}</tbody>
          </table>
        </div>
      </PageState>
      <ListPager {...pager} />
    </section>
  )
}

const coverReviewLabels = { pending: '待审核', approved: '已通过', rejected: '已驳回' }
const coverReviewDescriptions = {
  pending: '请查看原图后完成一次审核',
  approved: '审核已完成，图片可以在活动详情中展示',
  rejected: '审核已完成，活动详情将继续使用分类图片',
}

function EventCoverReview({ item, onReviewed }) {
  const dialog = useAdminDialog()
  const [attempt, setAttempt] = useState(0)
  const [photo, setPhoto] = useState(null)
  const [expanded, setExpanded] = useState(false)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const id = item.id
  useEffect(() => {
    if (!attempt) return
    const controller = new AbortController()
    let url
    api.eventCover(id, controller.signal).then((blob) => {
      if (controller.signal.aborted) return
      url = URL.createObjectURL(blob)
      setPhoto(url)
    }).catch((failure) => {
      if (!controller.signal.aborted) setError(failure.message)
    })
    return () => { controller.abort(); if (url) URL.revokeObjectURL(url) }
  }, [id, attempt])

  const review = async (status) => {
    const reason = status === 'rejected' ? await dialog.prompt('请输入图片驳回原因') : null
    if (status === 'rejected' && !reason?.trim()) return
    setBusy(true)
    setError('')
    try {
      await api.reviewEventCover(id, { status, reason, coverMediaId: item.cover_media_id, expectedStatus: item.cover_review_status })
      window.dispatchEvent(new Event('pending-event-covers-changed'))
      onReviewed()
    } catch (failure) { setError(failure.message) }
    finally { setBusy(false) }
  }
  const reviewStatus = item.cover_review_status ?? 'pending'
  const pending = reviewStatus === 'pending'
  const togglePhoto = () => {
    if (error) {
      setError('')
      setExpanded(true)
      setAttempt((value) => value + 1)
      return
    }
    if (expanded) {
      setExpanded(false)
      return
    }
    setExpanded(true)
    if (!photo) {
      setError('')
      setAttempt((value) => value + 1)
    }
  }
  return <section className="panel detail-section">
    <div className="section-heading"><div><span className="kicker">Cover moderation</span><h3>活动图片</h3></div></div>
    <div className={`cover-review-state cover-review-state-${reviewStatus}`} role="status">
      <span className="cover-review-state-icon" aria-hidden="true">{pending ? '○' : reviewStatus === 'approved' ? '✓' : '×'}</span>
      <div><strong>{coverReviewLabels[reviewStatus] ?? '状态未知'}</strong><small>{reviewStatus === 'rejected' && item.cover_review_reason ? `驳回原因：${item.cover_review_reason}` : coverReviewDescriptions[reviewStatus] ?? '请刷新页面确认审核状态'}</small></div>
    </div>
    {error && <p role="alert">{error}</p>}
    <div className="cover-preview-controls">
      <button className="button secondary" disabled={expanded && attempt > 0 && !photo && !error}
        aria-expanded={expanded} onClick={togglePhoto}>
        {error ? '重新加载图片' : expanded ? '收起图片' : photo ? '查看图片' : attempt > 0 ? '读取中…' : '查看图片'}
      </button>
    </div>
    {expanded && photo && <img className="review-cover-image" src={photo} alt="发布者上传的活动照片" />}
    {pending ? <div className="cover-review-actions">
      <button className="button cover-approve-button" disabled={!photo || busy} onClick={() => review('approved')}><span aria-hidden="true">✓</span>{busy ? '处理中…' : '通过图片'}</button>
      <button className="button cover-reject-button" disabled={!photo || busy} onClick={() => review('rejected')}><span aria-hidden="true">×</span>{busy ? '处理中…' : '驳回图片'}</button>
    </div> : <p className="cover-review-locked">审核结果已锁定。如用户更换图片，新图片会重新进入待审核队列。</p>}
  </section>
}

function EventDetail({ id, onBack, onOpenMessages }) {
  const [order, setOrder] = useListOrder()
  const dialog = useAdminDialog()
  const [notice, setNotice] = useState('')
  const [approvingUserId, setApprovingUserId] = useState(null)
  const resource = useResource(() => api.event(id), [id])
  const payload = resource.data?.data
  const item = payload?.item

  const moderate = async (nextStatus) => {
    const reason = await dialog.prompt(`处置活动「${item.title}」，请输入理由：`)
    if (reason === null) return
    try {
      await api.moderateEvent(item.id, { status: nextStatus, reasonCode: 'admin_decision', reason, actorUserId: null })
      setNotice('活动处置已完成并写入审计日志')
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }

  const remove = async () => {
    const reason = await dialog.prompt(`确认删除「${item.title}」，请输入原因`)
    if (!reason?.trim()) return
    try {
      await api.bulkModerateEvents({ action: 'delete', ids: [item.id], reason })
      window.dispatchEvent(new Event('pending-event-covers-changed'))
      onBack()
    } catch (error) { setNotice(error.message) }
  }

  const approveMember = async (member) => {
    setApprovingUserId(member.user_id)
    try {
      await api.approveEventMember(item.id, member.user_id, { actorUserId: null })
      setNotice(`已通过「${member.nickname ?? member.user_id}」的活动申请`)
      await resource.reload()
    } catch (error) {
      setNotice(error.message)
    } finally {
      setApprovingUserId(null)
    }
  }

  return (
    <PageState {...resource} onRetry={resource.reload}>
      {item && <div className="detail-page">
        <DetailHeader kicker="Event operations" title={item.title} subtitle={`活动 ID · ${item.id}`} status={item.status} onBack={onBack}
          actions={<><button className="button secondary" onClick={() => onOpenMessages(item)}>查看活动消息</button>{item.status === 'hidden' ? <button className="button secondary" onClick={() => moderate('published')}>恢复展示</button> : <button className="button ghost" onClick={() => moderate('hidden')}>隐藏活动</button>}{item.status !== 'cancelled' && <button className="button ghost" onClick={() => moderate('cancelled')}>取消活动</button>}<button className="button danger-button" onClick={remove}>删除活动</button></>} />
        {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
        {item.cover_media_id && <EventCoverReview key={item.cover_media_id} item={item} onReviewed={resource.reload} />}
        {!!payload.coverReviews?.length && <section className="panel detail-section"><div className="section-heading"><div><span className="kicker">Cover history</span><h3>图片审核记录</h3></div><span>{payload.coverReviews.length} 次</span></div><div className="detail-list">{payload.coverReviews.map((review) => <div className="detail-list-row" key={review.media_asset_id}><div><strong>{coverReviewLabels[review.status] ?? review.status}</strong><small>{review.reason || '无补充原因'} · 提交 {formatDate(review.submitted_at)}{review.reviewed_at ? ` · 审核 ${formatDate(review.reviewed_at)}` : ''}</small></div><Status value={review.status} /></div>)}</div></section>}
        <div className="detail-metrics">
          <MetricCard label="已通过" value={`${item.approved_count}/${item.capacity}`} note={`候补 ${item.waitlist_count ?? 0} 人`} />
          <MetricCard label="预计费用" value={Number(item.price_amount ?? 0) ? `₩${Number(item.price_amount).toLocaleString()}` : '免费'} note={item.price_currency ?? 'KRW'} tone="blue" />
          <MetricCard label="活动举报" value={item.report_count ?? 0} note="包含参与者活动反馈" tone="rose" />
          <MetricCard label="可见性" value={item.visibility} note={`审核方式 ${item.approval_mode}`} tone="amber" />
        </div>
        <div className="detail-layout event-detail-layout">
          <section className="panel detail-main-card">
            <div className="event-detail-hero"><div className="event-detail-symbol"><EmojiIcon emoji={item.category_icon} url={item.category_icon_url} size={64} /></div><div><span className="eyebrow">{item.category_name}</span><h3>{item.title}</h3><p>{item.description || '暂无活动介绍。'}</p></div></div>
            <dl className="detail-fields">
              <Field label="组织者" value={`${item.organizer_name ?? '未设置'} · 信誉 ${Number(item.organizer_trust_score ?? 0).toFixed(1)}`} wide />
              <Field label="活动地区" value={[item.city_code, item.district_code].filter(Boolean).join(' · ')} />
              <Field label="集合地点" value={item.place_name} />
              <Field label="详细地址" value={item.address_public} wide />
              <Field label="最低成行" value={`${item.min_participants ?? 1} 人`} />
              <Field label="语言" value={Array.isArray(item.language_codes) ? item.language_codes.join('、') : item.language_codes} />
              <Field label="创建时间" value={formatDate(item.created_at)} />
              <Field label="发布时间" value={formatDate(item.published_at)} />
              {item.cancellation_reason && <Field label="取消原因" value={item.cancellation_reason} wide />}
            </dl>
          </section>
          <aside className="detail-side-stack">
            <section className="panel"><div className="section-heading"><div><span className="kicker">Schedule</span><h3>时间安排</h3></div><span>{payload.schedules?.length ?? 0}</span></div><div className="detail-list">{payload.schedules?.map((schedule) => <div className="detail-list-row" key={schedule.id}><div><strong>{formatDate(schedule.starts_at)} — {formatDate(schedule.ends_at)}</strong><small>{schedule.timezone} · 签到开放 {formatDate(schedule.check_in_opens_at)}</small></div><Status value={schedule.status} /></div>)}</div></section>
            <section className="panel"><div className="section-heading"><div><span className="kicker">Moderation</span><h3>处置记录</h3></div><span>{payload.actions?.length ?? 0}</span></div><div className="detail-list">{payload.actions?.map((action) => <div className="detail-list-row" key={action.id}><div><strong>{action.action_type}</strong><small>{action.reason_note || action.reason_code || '未填写原因'} · {formatDate(action.created_at)}</small></div></div>)}{!payload.actions?.length && <p className="inline-empty">暂无处置记录</p>}</div></section>
          </aside>
        </div>
        <section className="panel detail-section">
          <div className="section-heading"><div><span className="kicker">Participants</span><h3>成员与申请</h3></div><span>{payload.members?.length ?? 0} 人</span></div>
          <PagedItems items={orderedRows(payload.members ?? [], order)} key={JSON.stringify(order)}>{(pageMembers) => (
          <div className="table-wrap"><table><thead><tr><SortHeader field="nickname" order={order} onSort={setOrder}>用户</SortHeader><SortHeader field="member_role" order={order} onSort={setOrder}>角色</SortHeader><SortHeader field="status" order={order} onSort={setOrder}>状态</SortHeader><SortHeader field="party_size" order={order} onSort={setOrder}>人数</SortHeader><SortHeader field="trust_score" order={order} onSort={setOrder}>信誉</SortHeader><SortHeader field="application_note" order={order} onSort={setOrder}>申请备注</SortHeader><SortHeader field="created_at" order={order} onSort={setOrder}>加入时间</SortHeader><th>操作</th></tr></thead><tbody>{pageMembers.map((member) => <tr key={member.user_id}>
            <td><div className="identity"><span className="avatar">{(member.nickname ?? '慕').slice(0, 1)}</span><div><strong>{member.nickname ?? '未设置昵称'}</strong><small>{member.user_id}</small></div></div></td>
            <td>{member.member_role === 'organizer' ? '组织者' : '参与者'}</td><td><Status value={member.status} /></td><td>{member.party_size}</td><td>{Number(member.trust_score ?? 0).toFixed(1)}</td><td className="text-cell">{member.application_note || member.rejection_reason || '—'}</td><td>{formatDate(member.created_at)}</td>
            <td>{member.status === 'applied' ? <button className="button approve-button" disabled={approvingUserId !== null} onClick={() => approveMember(member)}>{approvingUserId === member.user_id ? '处理中…' : '通过申请'}</button> : <span className="muted-action">—</span>}</td>
          </tr>)}</tbody></table></div>
          )}</PagedItems>
        </section>
        <section className="panel detail-section"><div className="section-heading"><div><span className="kicker">Reports</span><h3>举报与风险反馈</h3></div><span>{payload.reports?.length ?? 0} 条</span></div><div className="report-grid compact-reports">{payload.reports?.map((report) => <article className="report-card" key={report.id}><div className="report-top"><span className={`priority priority-${report.priority}`}>P{report.priority}</span><Status value={report.status} /><time>{formatDate(report.created_at)}</time></div><h4>{report.category_code}</h4><p>{report.description || '举报人未提供补充说明。'}</p><small>举报人：{report.reporter_name ?? report.reporter_user_id}</small></article>)}{!payload.reports?.length && <p className="inline-empty">该活动没有举报记录</p>}</div></section>
      </div>}
    </PageState>
  )
}

function Events({ pendingCovers, onOpenMessages }) {
  const [order, setOrder] = useListOrder()
  const [dates, setDates] = useState({})
  const dialog = useAdminDialog()
  const [search, setSearch] = useState('')
  const [status, setStatus] = useState('')
  const [coverReview, setCoverReview] = useState('')
  const [selectedId, setSelectedId] = useListDetail()
  const [notice, setNotice] = useState('')
  const [selection, setSelection] = useState({ scope: '', ids: [] })
  const [bulkBusy, setBulkBusy] = useState(false)
  const { resource, pager } = usePagedResource(api.events, { q: search, status, coverReview, ...order, ...dates })
  const rows = resource.data?.data ?? []
  const scope = JSON.stringify([search, status, coverReview, dates, order, pager.page])
  const selected = selection.scope === scope ? selection.ids.filter((id) => rows.some((row) => row.id === id)) : []

  const bulk = async (action, ids) => {
    const label = action === 'delete' ? '删除' : '隐藏'
    const reason = await dialog.prompt(`确认${label} ${ids.length} 场活动，请输入原因`)
    if (!reason?.trim()) return
    setBulkBusy(true)
    try {
      const result = await api.bulkModerateEvents({ action, ids, reason })
      setSelection({ scope, ids: [] })
      setNotice(`已${label} ${result.data.updated} 场，跳过 ${result.data.skipped} 场`)
      window.dispatchEvent(new Event('pending-event-covers-changed'))
      if (pager.page > 1) pager.onPage(1)
      else resource.reload()
    } catch (error) { setNotice(error.message) }
    finally { setBulkBusy(false) }
  }

  if (selectedId) return <EventDetail id={selectedId} onBack={() => { setSelectedId(null); resource.reload() }} onOpenMessages={onOpenMessages} />

  const moderate = async (event, nextStatus) => {
    const reason = await dialog.prompt(`处置活动「${event.title}」，请输入理由：`)
    if (reason === null) return
    try {
      await api.moderateEvent(event.id, { status: nextStatus, reasonCode: 'admin_decision', reason, actorUserId: null })
      setNotice('活动处置已完成')
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }

  return (
    <section className="panel full-panel management-panel">
      <div className="panel-heading management-heading"><div><span className="kicker">Supply operations</span><h3>活动管理</h3><p>检查供给质量、履约信息、成员构成和治理记录</p></div><span className="count-badge">{resource.data?.meta?.total ?? 0} 场活动</span></div>
      {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
      <FilterBar search={search} setSearch={setSearch} placeholder="搜索活动、组织者或中英韩地区">
        <select value={status} onChange={(event) => setStatus(event.target.value)}><option value="">全部状态</option><option value="draft">草稿</option><option value="published">已发布</option><option value="full">已满员</option><option value="hidden">已隐藏</option><option value="cancelled">已取消</option><option value="completed">已完成</option></select>
        <select aria-label="图片审核状态" value={coverReview} onChange={(event) => setCoverReview(event.target.value)}><option value="">全部图片状态</option>{Object.entries(coverReviewLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select>
        <button className="button secondary" onClick={() => { setSearch(''); setStatus(''); setCoverReview('pending') }}>待审图片 {pendingCovers}</button>
      </FilterBar>
      {selected.length > 0 && <div className="filter-bar"><span>已选 {selected.length} 场</span>
        <button className="button secondary" disabled={bulkBusy || resource.loading} onClick={() => bulk('hide', selected)}>批量隐藏</button>
        <button className="button danger-button" disabled={bulkBusy || resource.loading} onClick={() => bulk('delete', selected)}>批量删除</button>
      </div>}
      <DateRangeFilter label="活动日期" value={dates} onApply={setDates} />
      <PageState {...resource} empty={!rows.length} onRetry={resource.reload}>
        <div className="table-wrap management-table"><table><thead><tr><th><input type="checkbox" aria-label="全选本页活动" checked={rows.length > 0 && selected.length === rows.length} onChange={(e) => setSelection({ scope, ids: e.target.checked ? rows.map((row) => row.id) : [] })} /></th><SortHeader field="title" order={order} onSort={setOrder}>活动</SortHeader><SortHeader field="organizer" order={order} onSort={setOrder}>组织者</SortHeader><SortHeader field="starts" order={order} onSort={setOrder}>时间 / 地点</SortHeader><SortHeader field="attendance" order={order} onSort={setOrder}>参与情况</SortHeader><SortHeader field="reports" order={order} onSort={setOrder}>治理信号</SortHeader><SortHeader field="status" order={order} onSort={setOrder}>状态</SortHeader><th>操作</th></tr></thead><tbody>{rows.map((event) => (
          <tr key={event.id} className="clickable-row" onDoubleClick={() => setSelectedId(event.id)}>
            <td><input type="checkbox" aria-label={`选择 ${event.title}`} checked={selected.includes(event.id)} onChange={(e) => setSelection({ scope, ids: e.target.checked ? [...selected, event.id] : selected.filter((id) => id !== event.id) })} /></td>
            <td className="event-name-cell"><button type="button" className="detail-name-link event-name" onClick={() => setSelectedId(event.id)} aria-label={`查看活动 ${event.title} 的详情`}><span><EmojiIcon emoji={event.category_icon} url={event.category_icon_url} /></span><span><strong>{event.title}</strong><small>{event.category_name} · {event.id}</small></span></button></td>
            <td><strong>{event.organizer_name ?? '未设置'}</strong><small className="block-note">{event.city_code || '地区未设置'}</small></td>
            <td><strong>{formatDate(event.starts_at)}</strong><small className="block-note">{event.place_name ?? event.district_code ?? event.city_code ?? '地点未设置'}</small></td>
            <td><strong>{event.approved_count}/{event.capacity}</strong><small className="block-note">候补 {event.waitlist_count}</small></td>
            <td><span className={Number(event.report_count) ? 'signal-count danger-text' : 'signal-count'}>{event.report_count}</span><small className="cell-note"> 条举报</small></td>
            <td><Status value={event.status} />{event.cover_media_id && <small className="block-note">{coverReviewLabels[event.cover_review_status]}</small>}</td>
            <td><div className="row-actions"><button className="view-button" onClick={() => setSelectedId(event.id)}>查看详情</button><button onClick={() => onOpenMessages(event)}>消息</button>{event.status === 'hidden' ? <button onClick={() => moderate(event, 'published')}>恢复</button> : <button onClick={() => moderate(event, 'hidden')}>隐藏</button>}</div></td>
          </tr>
        ))}</tbody></table></div>
      </PageState>
      <ListPager {...pager} />
    </section>
  )
}

function MessageMedia({ messageId, mimeType }) {
  const [url, setUrl] = useState('')
  const [error, setError] = useState('')
  useEffect(() => {
    const controller = new AbortController()
    let objectUrl = ''
    api.messageMedia(messageId, controller.signal).then((blob) => {
      objectUrl = URL.createObjectURL(blob)
      setUrl(objectUrl)
    }).catch((reason) => {
      if (reason.name !== 'AbortError') setError(reason.message)
    })
    return () => {
      controller.abort()
      if (objectUrl) URL.revokeObjectURL(objectUrl)
    }
  }, [messageId])
  if (error) return <p className="inline-empty">{error}</p>
  if (!url) return <div className="message-media-loading">正在读取附件…</div>
  if (mimeType?.startsWith('image/')) return <img className="message-media-preview" src={url} alt="消息附件" />
  return <a className="button secondary" href={url} download>下载消息附件</a>
}

function MessageDetail({ id, onBack, onOpenConversation }) {
  const dialog = useAdminDialog()
  const [notice, setNotice] = useState('')
  const resource = useResource(() => api.message(id), [id])
  const payload = resource.data?.data
  const item = payload?.item
  const state = item?.deleted_at ? 'hidden' : item?.recalled_at ? 'recalled' : 'visible'
  const moderate = async (action) => {
    const label = action === 'hide' ? '隐藏' : '恢复'
    const reason = await dialog.prompt(`${label}该消息，请填写处置原因（将写入审计记录）：`)
    if (!reason?.trim()) return
    try {
      await api.moderateMessage(id, { action, reason, actorUserId: null })
      setNotice(`消息已${label}`)
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }
  return (
    <PageState {...resource} empty={!item} onRetry={resource.reload}>
      {item && <div className="detail-page message-detail-page">
        <DetailHeader kicker="Message governance" title={item.sender_name ?? '系统消息'} subtitle={`${item.conversation_type === 'event' ? '活动群聊' : '私信'} · ${item.conversation_id}`} status={state} onBack={onBack}
          actions={<><button className="button secondary" onClick={() => onOpenConversation(item)}>查看完整会话</button>{item.deleted_at
            ? <button className="button secondary" onClick={() => moderate('restore')}>恢复显示</button>
            : <button className="button danger-button" onClick={() => moderate('hide')}>隐藏消息</button>}</>} />
        {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
        <div className="detail-layout">
          <section className="panel detail-main-card">
            <div className="section-heading"><div><span className="kicker">Content</span><h3>消息内容</h3></div><Status value={state} /></div>
            <div className="message-full-body">{item.recalled_at ? '该消息已由发送者撤回' : item.body || (item.media_asset_id ? '附件消息' : '无文本内容')}</div>
            {item.media_asset_id && <MessageMedia messageId={item.id} mimeType={item.media_mime_type} />}
            <dl className="detail-fields message-fields">
              <Field label="消息编号" value={item.id} wide /><Field label="发送者" value={`${item.sender_name ?? '已注销用户'} · ${item.sender_user_id ?? '—'}`} wide />
              <Field label="消息类型" value={item.message_type} /><Field label="发送时间" value={formatDate(item.created_at)} />
              <Field label="编辑时间" value={formatDate(item.edited_at)} /><Field label="撤回时间" value={formatDate(item.recalled_at)} />
              <Field label="隐藏时间" value={formatDate(item.deleted_at)} /><Field label="关联活动" value={item.event_title ?? item.event_id} />
            </dl>
          </section>
          <aside className="detail-side-stack">
            <section className="panel"><div className="section-heading"><div><span className="kicker">Reports</span><h3>举报记录</h3></div><span>{payload.reports?.length ?? 0}</span></div>
              <div className="detail-list">{payload.reports?.map((report) => <div className="detail-list-row report-row" key={report.id}><div><strong>{report.category_code}</strong><small>{report.description || '无补充说明'} · {formatDate(report.created_at)}</small></div><Status value={report.status} /></div>)}{!payload.reports?.length && <p className="inline-empty">没有举报记录</p>}</div>
            </section>
            <section className="panel"><div className="section-heading"><div><span className="kicker">Audit trail</span><h3>处置记录</h3></div><span>{payload.actions?.length ?? 0}</span></div>
              <div className="detail-list">{payload.actions?.map((action) => <div className="detail-list-row" key={action.id}><div><strong>{action.action_type}</strong><small>{action.reason_note || action.reason_code || '无说明'} · {formatDate(action.created_at)}</small></div></div>)}{!payload.actions?.length && <p className="inline-empty">尚无管理处置</p>}</div>
            </section>
          </aside>
        </div>
        <section className="panel detail-section"><div className="section-heading"><div><span className="kicker">Conversation context</span><h3>会话上下文</h3><p>目标消息附近最多 11 条，仅用于治理判断。</p></div></div>
          <div className="message-context">{payload.context?.map((message) => <article className={`context-message ${message.id === item.id ? 'target' : ''} ${message.deleted_at ? 'hidden' : ''}`} key={message.id}><header><strong>{message.sender_name ?? '已注销用户'}</strong><time>{formatDate(message.created_at)}</time></header><p>{message.recalled_at ? '已撤回' : message.body || `[${message.message_type}]`}</p><small>{message.id}</small></article>)}</div>
        </section>
      </div>}
    </PageState>
  )
}

function Messages({ messageEventFilter, onClearMessageEventFilter }) {
  const [order, setOrder] = useListOrder()
  const [dates, setDates] = useState({})
  const [queryInput, setQueryInput] = useState('')
  const [query, setQuery] = useState('')
  const [conversationType, setConversationType] = useState('')
  const [messageType, setMessageType] = useState('')
  const [status, setStatus] = useState('')
  const [days, setDays] = useState('30')
  const [reportedOnly, setReportedOnly] = useState(false)
  const [selectedId, setSelectedId] = useListDetail()
  const [conversationFilter, setConversationFilter] = useState(null)
  const [cursors, setCursors] = useState([null])
  const cursor = cursors.at(-1)
  const resource = useResource(() => api.messages({ q: query, eventId: messageEventFilter?.id, conversationId: conversationFilter?.id, conversationType, messageType, status, days, reportedOnly, ...cursor, ...order, ...dates }), [query, messageEventFilter?.id, conversationFilter?.id, conversationType, messageType, status, days, reportedOnly, cursor, order, dates])
  const rows = resource.data?.data ?? []
  const next = resource.data?.meta?.next
  const resetPage = (setter, value) => { setter(value); setCursors([null]) }
  const submit = (event) => {
    event.preventDefault()
    const value = queryInput.trim()
    if (value === query && !cursor) resource.reload()
    else resetPage(setQuery, value)
  }
  const openConversation = (item) => {
    setConversationFilter({ id: item.conversation_id, title: item.event_title ?? item.conversation_title ?? item.conversation_id })
    setSelectedId(null)
    setQueryInput('')
    setQuery('')
    setConversationType('')
    setMessageType('')
    setStatus('')
    setDays('93')
    setReportedOnly(false)
    setCursors([null])
  }
  if (selectedId) return <MessageDetail id={selectedId} onBack={() => { setSelectedId(null); resource.reload() }} onOpenConversation={openConversation} />
  return (
    <section className="panel full-panel management-panel">
      <div className="panel-heading management-heading"><div><span className="kicker">Message governance</span><h3>消息管理</h3><p>按时间游标分页查看消息、举报与处置历史；详情访问及管理操作均写入审计。</p></div><span className="count-badge">本页 {rows.length} 条</span></div>
      {messageEventFilter && <div className="active-message-filter" role="status"><div><strong>当前活动：{messageEventFilter.title}</strong><small>{messageEventFilter.id}</small></div><button className="button secondary" onClick={onClearMessageEventFilter}>查看全部消息</button></div>}
      {conversationFilter && <div className="active-message-filter conversation-message-filter" role="status"><div><strong>完整会话：{conversationFilter.title}</strong><small>{conversationFilter.id} · 按保留期分页展示</small></div><button className="button secondary" onClick={() => { setConversationFilter(null); setCursors([null]) }}>{messageEventFilter ? '返回活动消息' : '查看全部消息'}</button></div>}
      <form className="filter-bar message-filters" onSubmit={submit}>
        <label className="search-box"><input aria-label="消息搜索" placeholder="正文、发送者、活动、中英韩地区或 UUID" value={queryInput} onChange={(event) => setQueryInput(event.target.value)} maxLength={100} /></label>
        <button className="button secondary" type="submit">搜索</button>
        <select aria-label="会话类型" value={conversationType} onChange={(event) => resetPage(setConversationType, event.target.value)}><option value="">全部会话</option><option value="event">活动群聊</option><option value="direct">私信</option></select>
        <select aria-label="消息类型" value={messageType} onChange={(event) => resetPage(setMessageType, event.target.value)}><option value="">全部消息</option><option value="text">文字</option><option value="image">图片</option><option value="file">文件</option><option value="system">系统消息</option></select>
        <select aria-label="消息状态" value={status} onChange={(event) => resetPage(setStatus, event.target.value)}><option value="">全部状态</option><option value="visible">正常</option><option value="hidden">已隐藏</option><option value="recalled">已撤回</option></select>
        <select aria-label="时间范围" value={days} onChange={(event) => resetPage(setDays, event.target.value)}><option value="1">24 小时</option><option value="7">最近 7 天</option><option value="30">最近 30 天</option><option value="93">全部保留期</option></select>
        <label className="filter-check"><input type="checkbox" checked={reportedOnly} onChange={(event) => resetPage(setReportedOnly, event.target.checked)} /> 仅被举报</label>
      </form>
      <DateRangeFilter label="发送日期" value={dates} onApply={(value) => { setDates(value); setCursors([null]) }} />
      <PageState {...resource} empty={!rows.length} onRetry={resource.reload}>
        <div className="table-wrap management-table"><table><thead><tr><SortHeader field="date" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>时间</SortHeader><SortHeader field="sender" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>发送者</SortHeader><SortHeader field="conversation" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>会话</SortHeader><SortHeader field="body" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>内容摘要</SortHeader><SortHeader field="reports" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>举报</SortHeader><SortHeader field="status" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>状态</SortHeader><th>操作</th></tr></thead><tbody>{rows.map((message) => {
          const messageStatus = message.deleted_at ? 'hidden' : message.recalled_at ? 'recalled' : 'visible'
          return <tr key={message.id} className="clickable-row" onDoubleClick={() => setSelectedId(message.id)}>
            <td><strong>{formatDate(message.created_at)}</strong><small className="block-note">{message.message_type}{message.edited_at ? ' · 已编辑' : ''}</small></td>
            <td><strong>{message.sender_name ?? '已注销用户'}</strong><small className="block-note">{message.sender_user_id ?? '—'}</small></td>
            <td><strong>{message.conversation_type === 'event' ? '活动群聊' : '私信'}</strong><small className="block-note">{message.event_title ?? message.conversation_title ?? message.conversation_id}</small></td>
            <td className="message-preview-cell"><span>{message.recalled_at ? '已撤回' : message.body_preview || (message.has_media ? '附件消息' : '无文本内容')}</span><small>{message.id}</small></td>
            <td><span className={Number(message.report_count) ? 'signal-count danger-text' : 'signal-count'}>{message.report_count}</span></td>
            <td><Status value={messageStatus} /></td><td><button className="view-button" onClick={() => setSelectedId(message.id)}>查看上下文</button></td>
          </tr>
        })}</tbody></table></div>
      </PageState>
      <nav className="grid-pager" aria-label="消息分页"><span className="grid-pager-count" aria-live="polite">{resource.loading ? '正在加载…' : `本页 ${rows.length} 条`}</span><div className="grid-pager-controls">
        <button type="button" title="首页" aria-label="首页" disabled={!cursor || resource.loading} onClick={() => setCursors([null])}>↤</button>
        <button type="button" title="上一页" aria-label="上一页" disabled={!cursor || resource.loading} onClick={() => setCursors(cursors.slice(0, -1))}>←</button>
        <span className="grid-pager-current" aria-current="page">{cursors.length}</span>
        <button type="button" title="下一页" aria-label="下一页" disabled={!next || resource.loading} onClick={() => setCursors([...cursors, next])}>→</button>
      </div></nav>
    </section>
  )
}

function Reports() {
  const [order, setOrder] = useListOrder()
  const [dates, setDates] = useState({})
  const dialog = useAdminDialog()
  const [search, setSearch] = useState('')
  const [status, setStatus] = useState('submitted')
  const [notice, setNotice] = useState('')
  const { resource, pager } = usePagedResource(api.reports, { status, q: search, ...order, ...dates })
  const rows = resource.data?.data ?? []

  const update = async (report, nextStatus) => {
    const note = await dialog.prompt('请输入处置说明：')
    if (note === null) return
    try {
      await api.updateReport(report.id, {
        status: nextStatus,
        resolutionCode: nextStatus === 'dismissed' ? 'no_violation' : nextStatus === 'resolved' ? 'action_taken' : null,
        note,
        rowVersion: report.row_version,
        actorUserId: null,
      })
      setNotice('举报状态已更新')
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }

  return (
    <section className="panel full-panel">
      <div className="panel-heading"><div><span className="kicker">Trust & safety</span><h3>举报治理</h3><p>按风险优先级处理用户、活动和消息举报</p></div><span className="count-badge critical">{resource.data?.meta?.total ?? 0} 条</span></div>
      {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
      <div className="tabs">
        {['submitted', 'triaged', 'investigating', 'appealed', 'resolved', 'dismissed', ''].map((item) => (
          <button className={status === item ? 'active' : ''} key={item || 'all'} onClick={() => setStatus(item)}>{item ? statusText[item] : '全部'}</button>
        ))}
      </div>
      <FilterBar search={search} setSearch={setSearch} placeholder="搜索举报内容、用户、活动或编号">
        <ListSortOptions order={order} onSort={setOrder} columns={[['priority', '优先级'], ['date', '举报时间'], ['reporter', '举报人'], ['target', '对象']]} />
      </FilterBar>
      <DateRangeFilter label="举报日期" value={dates} onApply={setDates} />
      <PageState {...resource} empty={!rows.length} onRetry={resource.reload}>
        <div className="report-grid">
          {rows.map((report) => (
            <article className="report-card" key={report.id}>
              <div className="report-top"><span className={`priority priority-${report.priority}`}>P{report.priority}</span><Status value={report.status} /><time>{formatDate(report.created_at)}</time></div>
              <h4>{report.category_code}</h4>
              <p>{report.description || '举报人未提供补充说明。'}</p>
              <dl><div><dt>对象</dt><dd>{report.target_type} · {report.target_summary || report.target_id.slice(0, 8)}</dd></div><div><dt>举报人</dt><dd>{report.reporter_name ?? '未知用户'}</dd></div><div><dt>证据</dt><dd>{report.evidence_count} 项</dd></div></dl>
              <div className="card-actions">
                {report.status === 'submitted' && <button className="button secondary" onClick={() => update(report, 'triaged')}>完成分诊</button>}
                {!['resolved', 'dismissed'].includes(report.status) && <button className="button dark" onClick={() => update(report, 'investigating')}>开始调查</button>}
                {!['resolved', 'dismissed'].includes(report.status) && <button className="button primary" onClick={() => update(report, 'resolved')}>处置完成</button>}
                {!['resolved', 'dismissed'].includes(report.status) && <button className="button ghost" onClick={() => update(report, 'dismissed')}>驳回</button>}
              </div>
            </article>
          ))}
        </div>
      </PageState>
      <ListPager {...pager} />
    </section>
  )
}

const categoryPayload = (category, overrides = {}) => ({
  code: category.code,
  nameZhCn: category.name_zh_cn,
  nameEnUs: category.name_en_us || null,
  nameKoKr: category.name_ko_kr || null,
  descriptionZhCn: category.description_zh_cn || null,
  descriptionEnUs: category.description_en_us || null,
  descriptionKoKr: category.description_ko_kr || null,
  icon: category.icon || null,
  iconKey: category.icon_key || null,
  color: category.color || null,
  parentId: category.parent_id || null,
  sortOrder: Number(category.sort_order || 0),
  isActive: Boolean(category.is_active),
  isFeatured: Boolean(category.is_featured),
  ...overrides,
})

function CategoryEditor({ category, rows, onClose, onSaved }) {
  const [form, setForm] = useState(category ? categoryPayload(category) : {
    code: '', nameZhCn: '', nameEnUs: '', nameKoKr: '',
    descriptionZhCn: '', descriptionEnUs: '', descriptionKoKr: '',
    icon: '✨', iconKey: null, color: '#1F7A55', parentId: null,
    sortOrder: 10, isActive: true, isFeatured: false,
  })
  const [status, setStatus] = useState('')
  const parents = rows.filter((row) => row.level === 1 && row.id !== category?.id)
  const update = (key, value) => setForm((current) => ({ ...current, [key]: value }))
  const submit = async (event) => {
    event.preventDefault()
    setStatus('保存中…')
    try {
      if (category) await api.updateCategory(category.id, form)
      else await api.createCategory(form)
      onSaved(category ? '分类资料已更新' : '新分类已创建')
    } catch (error) { setStatus(error.message) }
  }
  return (
    <div className="dialog-backdrop" onMouseDown={onClose}>
      <form className="dialog category-dialog" onSubmit={submit} onMouseDown={(event) => event.stopPropagation()}>
        <div className="dialog-head"><div><span className="kicker">Taxonomy editor</span><h3>{category ? '编辑分类' : '新建分类'}</h3></div><button type="button" aria-label="关闭弹窗" onClick={onClose}>×</button></div>
        <div className="category-form-grid">
          <label>父级分类<select value={form.parentId ?? ''} onChange={(e) => update('parentId', e.target.value || null)}><option value="">无（作为大分类）</option>{parents.map((row) => <option key={row.id} value={row.id}>{'　'.repeat(row.level - 1)}{row.full_path}</option>)}</select></label>
          <label>唯一代码<input required pattern="[a-z0-9_]+" value={form.code} onChange={(e) => update('code', e.target.value.toLowerCase())} placeholder="例如 outdoor_hiking" /></label>
          <label>图标 Emoji<input value={form.icon ?? ''} onChange={(e) => update('icon', e.target.value)} /></label>
          <label>图标素材<EmojiAssetSelect value={form.iconKey} onChange={(key) => update('iconKey', key)} /></label>
          <label>主题颜色<input type="color" value={form.color || '#1F7A55'} onChange={(e) => update('color', e.target.value)} /></label>
          <label>中文名称<input required value={form.nameZhCn} onChange={(e) => update('nameZhCn', e.target.value)} /></label>
          <label>English<input value={form.nameEnUs ?? ''} onChange={(e) => update('nameEnUs', e.target.value)} /></label>
          <label>한국어<input value={form.nameKoKr ?? ''} onChange={(e) => update('nameKoKr', e.target.value)} /></label>
          <label>排序<input type="number" value={form.sortOrder} onChange={(e) => update('sortOrder', Number(e.target.value))} /></label>
        </div>
        <label>中文说明<textarea rows="2" value={form.descriptionZhCn ?? ''} onChange={(e) => update('descriptionZhCn', e.target.value)} /></label>
        <div className="category-form-grid">
          <label>English description<textarea rows="2" value={form.descriptionEnUs ?? ''} onChange={(e) => update('descriptionEnUs', e.target.value)} /></label>
          <label>한국어 설명<textarea rows="2" value={form.descriptionKoKr ?? ''} onChange={(e) => update('descriptionKoKr', e.target.value)} /></label>
        </div>
        <label className="category-active"><input type="checkbox" checked={form.isActive} onChange={(e) => update('isActive', e.target.checked)} /> 在 App 中启用此分类</label>
        {!form.parentId && <label className="category-active"><input type="checkbox" checked={form.isFeatured} onChange={(e) => update('isFeatured', e.target.checked)} /> 默认展示在发布页</label>}
        {status && <p className="dialog-status">{status}</p>}
        <div className="dialog-actions"><button type="button" className="button ghost" onClick={onClose}>取消</button><button className="button primary">保存分类</button></div>
      </form>
    </div>
  )
}

function Categories() {
  const [order, setOrder] = useListOrder()
  const [dates, setDates] = useState({})
  const [coverCategory, setCoverCategory] = useState(null)
  const dialog = useAdminDialog()
  const [notice, setNotice] = useState('')
  const [level, setLevel] = useState(0)
  const [search, setSearch] = useState('')
  const [editing, setEditing] = useState(undefined)
  const resource = useResource(api.categories, [])
  const rows = resource.data?.data ?? []
  const visible = orderedRows(rows.filter((row) =>
    (!level || row.level === level) && inDateRange(row.created_at, dates) &&
    matchesListSearch(search, row.full_path, row.code, row.name_en_us, row.name_ko_kr)), order)
  const toggle = async (category) => {
    try {
      await api.updateCategory(category.id, categoryPayload(category, { isActive: !category.is_active }))
      setNotice('分类状态已更新')
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }
  const saved = (message) => { setEditing(undefined); setNotice(message); resource.reload() }
  return (
    <section className="panel full-panel">
      <div className="panel-heading"><div><span className="kicker">Three-level taxonomy</span><h3>活动分类</h3><p>大分类用于导航，中分类用于聚合，小分类供发布活动时最终选择</p></div><button className="button primary" onClick={() => setEditing(null)}>＋ 新建分类</button></div>
      {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
      <div className="category-summary">
        {[['全部', 0], ['大分类', 1], ['小分类', 2]].map(([label, value]) => <button className={level === value ? 'active' : ''} key={value} onClick={() => setLevel(value)}><strong>{value ? rows.filter((r) => r.level === value).length : rows.length}</strong><span>{label}</span></button>)}
      </div>
      <FilterBar search={search} setSearch={setSearch} placeholder="搜索分类路径、代码或多语言名称">
        <ListSortOptions order={order} onSort={setOrder} columns={[['name_zh_cn', '名称'], ['level', '层级'], ['sort_order', '排序值'], ['event_count', '活动数']]} />
      </FilterBar>
      <DateRangeFilter label="创建日期" value={dates} onApply={setDates} />
      <PageState {...resource} empty={!visible.length} onRetry={resource.reload}>
        <PagedItems items={visible} key={JSON.stringify([level, search, dates, order])}>{(pageItems) => (
        <div className="category-grid">{pageItems.map((category) => (
          <article className={`category-card level-${category.level} ${category.is_active ? '' : 'disabled'}`} key={category.id} style={{ '--category-color': category.color || '#1F7A55' }}>
            <span className="category-icon"><EmojiIcon emoji={category.icon} url={category.icon_url} /></span>
            <div className="category-copy"><span className="category-level">{category.level === 1 ? '大分类' : '小分类'}</span><h4>{category.name_zh_cn}</h4><p className="category-path">{category.full_path}</p><p>{category.name_en_us || '未设置英文'} · {category.name_ko_kr || '未设置韩文'}</p><p>{category.description_zh_cn || '暂无分类说明'}</p><small>{category.child_count} 个子类 · {category.event_count} 场活动 · 排序 {category.sort_order}</small><code>{category.code}</code></div>
            <div className="category-actions"><button onClick={() => setEditing(category)}>编辑</button><button onClick={() => setCoverCategory(category)}>封面</button><button className="danger" onClick={async () => { if (!(await dialog.confirm(`确认删除「${category.name_zh_cn}」？`))) return; try { await api.deleteCategory(category.id); setNotice('分类已删除'); resource.reload() } catch (error) { setNotice(error.message) } }}>删除</button><label className="switch"><input type="checkbox" checked={category.is_active} onChange={() => toggle(category)} /><span /></label></div>
            <CategoryCoverPreview category={category} rows={rows} />
          </article>
        ))}</div>
        )}</PagedItems>
      </PageState>
      {editing !== undefined && <CategoryEditor category={editing} rows={rows} onClose={() => setEditing(undefined)} onSaved={saved} />}
      {coverCategory && <CategoryCoverEditor category={coverCategory} rows={rows} onClose={() => setCoverCategory(null)} onSaved={(message) => { setCoverCategory(null); setNotice(message); resource.reload() }} />}
    </section>
  )
}

const regionPayload = (region, overrides = {}) => ({
  code: region.code,
  parentCode: region.parent_code || null,
  level: Number(region.level),
  nameZhCn: region.name_zh_cn,
  nameKoKr: region.name_ko_kr,
  nameEnUs: region.name_en_us,
  sortOrder: Number(region.sort_order || 0),
  isActive: Boolean(region.is_active),
  ...overrides,
})

const regionLevelLabels = { 1: '城市/道', 2: '区/市/郡', 3: '下辖区' }

function RegionEditor({ region, regions, onClose, onSaved }) {
  const [form, setForm] = useState(region ? regionPayload(region) : {
    code: '', parentCode: null, level: 1, nameZhCn: '', nameKoKr: '', nameEnUs: '', sortOrder: 10, isActive: true,
  })
  const [status, setStatus] = useState('')
  const update = (key, value) => setForm((current) => ({ ...current, [key]: value }))
  const submit = async (event) => {
    event.preventDefault()
    setStatus('保存中…')
    try {
      const body = { ...form, parentCode: form.level === 1 ? null : form.parentCode }
      if (region) await api.updateRegion(region.code, body)
      else await api.createRegion(body)
      onSaved(region ? '地区资料已更新' : '地区已创建')
    } catch (error) { setStatus(error.message) }
  }
  return (
    <div className="dialog-backdrop" onMouseDown={onClose}>
      <form className="dialog" onSubmit={submit} onMouseDown={(event) => event.stopPropagation()}>
        <div className="dialog-head"><div><span className="kicker">Region editor</span><h3>{region ? '编辑地区' : '新建地区'}</h3></div><button type="button" aria-label="关闭弹窗" onClick={onClose}>×</button></div>
        <label>层级<select value={form.level} onChange={(e) => setForm((current) => ({ ...current, level: Number(e.target.value), parentCode: null }))}>{Object.entries(regionLevelLabels).map(([level, label]) => <option key={level} value={level}>{label}</option>)}</select></label>
        {form.level > 1 && <label>上级地区<select required value={form.parentCode ?? ''} onChange={(e) => update('parentCode', e.target.value)}><option value="">请选择</option>{regions.filter((parent) => parent.level === form.level - 1 && parent.code !== form.code).map((parent) => <option key={parent.code} value={parent.code}>{parent.name_zh_cn}（{parent.code}）</option>)}</select></label>}
        <label>标准代码<input required readOnly={Boolean(region)} value={form.code} onChange={(e) => update('code', e.target.value.toUpperCase())} placeholder="例如 KR-11" /></label>
        <label>中文名称<input required value={form.nameZhCn} onChange={(e) => update('nameZhCn', e.target.value)} /></label>
        <label>한국어<input required value={form.nameKoKr} onChange={(e) => update('nameKoKr', e.target.value)} /></label>
        <label>English<input required value={form.nameEnUs} onChange={(e) => update('nameEnUs', e.target.value)} /></label>
        <label>排序<input type="number" value={form.sortOrder} onChange={(e) => update('sortOrder', Number(e.target.value))} /></label>
        <label className="category-active"><input type="checkbox" checked={form.isActive} onChange={(e) => update('isActive', e.target.checked)} /> 在 App 中启用此地区</label>
        {status && <p className="dialog-status">{status}</p>}
        <div className="dialog-actions"><button type="button" className="button ghost" onClick={onClose}>取消</button><button className="button primary">保存地区</button></div>
      </form>
    </div>
  )
}

function Regions() {
  const [order, setOrder] = useListOrder()
  const [dates, setDates] = useState({})
  const [search, setSearch] = useState('')
  const dialog = useAdminDialog()
  const [notice, setNotice] = useState('')
  const [editing, setEditing] = useState(undefined)
  const resource = useResource(api.regions, [])
  const rows = resource.data?.data ?? []
  const visible = orderedRows(rows.filter((row) => inDateRange(row.created_at, dates) &&
    matchesListSearch(search, row.name_zh_cn, row.name_ko_kr, row.name_en_us, row.code, row.parent_name)), order)
  const saved = (message) => { setEditing(undefined); setNotice(message); resource.reload() }
  const toggle = async (region) => {
    try {
      await api.updateRegion(region.code, regionPayload(region, { isActive: !region.is_active }))
      setNotice('地区状态已更新')
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }
  return (
    <section className="panel full-panel">
      <div className="panel-heading"><div><span className="kicker">Administrative regions</span><h3>行政地区</h3><p>标准代码保持稳定，名称、排序和 App 可见状态可由运营维护</p></div><button className="button primary" onClick={() => setEditing(null)}>＋ 新建地区</button></div>
      {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
      <FilterBar search={search} setSearch={setSearch} placeholder="搜索中英韩地区或代码" />
      <DateRangeFilter label="创建日期" value={dates} onApply={setDates} />
      <PageState {...resource} empty={!visible.length} onRetry={resource.reload}>
        <PagedItems items={visible} key={JSON.stringify([search, dates, order])}>{(pageItems) => (
        <div className="table-wrap"><table><thead><tr><SortHeader field="name_zh_cn" order={order} onSort={setOrder}>地区</SortHeader><SortHeader field="code" order={order} onSort={setOrder}>代码</SortHeader><SortHeader field="level" order={order} onSort={setOrder}>层级</SortHeader><SortHeader field="name_en_us" order={order} onSort={setOrder}>English / 한국어</SortHeader><SortHeader field="event_count" order={order} onSort={setOrder}>活动</SortHeader><SortHeader field="is_active" order={order} onSort={setOrder}>启用</SortHeader><th>操作</th></tr></thead><tbody>{pageItems.map((region) => (
          <tr key={region.code}><td><strong>{region.name_zh_cn}</strong><small className="block-note">{region.parent_name || '一级地区'}</small></td><td><code>{region.code}</code></td><td>{regionLevelLabels[region.level]}</td><td>{region.name_en_us}<small className="block-note">{region.name_ko_kr}</small></td><td>{region.event_count}</td><td><label className="switch"><input type="checkbox" checked={region.is_active} onChange={() => toggle(region)} /><span /></label></td><td><div className="row-actions"><button onClick={() => setEditing(region)}>编辑</button><button className="danger" onClick={async () => { if (!(await dialog.confirm(`确认删除「${region.name_zh_cn}」？`))) return; try { await api.deleteRegion(region.code); setNotice('地区已删除'); resource.reload() } catch (error) { setNotice(error.message) } }}>删除</button></div></td></tr>
        ))}</tbody></table></div>
        )}</PagedItems>
      </PageState>
      {editing !== undefined && <RegionEditor region={editing} regions={rows} onClose={() => setEditing(undefined)} onSaved={saved} />}
    </section>
  )
}

function SystemAvatars() {
  const [notice, setNotice] = useState('')
  const resource = useResource(api.systemAvatars, [])
  const rows = resource.data?.data ?? []
  const upload = async (event) => {
    event.preventDefault()
    const formElement = event.currentTarget
    const form = new FormData(formElement)
    try {
      await api.uploadSystemAvatar(form)
      setNotice('系统头像已上传')
      formElement.reset()
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }
  const toggle = async (avatar) => {
    try {
      await api.updateSystemAvatar(avatar.id, {
        code: avatar.code,
        nameZhCn: avatar.name_zh_cn,
        nameEnUs: avatar.name_en_us,
        nameKoKr: avatar.name_ko_kr,
        sortOrder: avatar.sort_order,
        isActive: !avatar.is_active,
      })
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }
  return (
    <section className="panel full-panel">
      <div className="panel-heading"><div><span className="kicker">Avatar library</span><h3>系统头像库</h3><p>仅接收 512×512 JPEG，文件最大 1 MB</p></div></div>
      {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
      <form className="avatar-upload" onSubmit={upload}>
        <input required name="code" placeholder="唯一代码，如 forest_fox" />
        <input required name="nameZhCn" placeholder="中文名称" />
        <input required name="nameEnUs" placeholder="English name" />
        <input required name="nameKoKr" placeholder="한국어 이름" />
        <input name="sortOrder" type="number" defaultValue={rows.length * 10 + 10} />
        <FilePicker required name="image" accept="image/jpeg" buttonText="选择头像" label="头像JPEG图片" />
        <button className="button primary">上传头像</button>
      </form>
      <PageState {...resource} empty={!rows.length} onRetry={resource.reload}>
        <LocalListTools rows={rows} columns={[['name_zh_cn', '名称'], ['sort_order', '排序值'], ['created_at', '创建时间'], ['is_active', '启用状态']]}
          searchFields={(row) => [row.name_zh_cn, row.name_en_us, row.name_ko_kr, row.code]} dateField="created_at" dateLabel="创建日期">
          {(visible, key) => <PagedItems items={visible} key={key}>{(pageItems) => (
        <div className="avatar-grid">{pageItems.map((avatar) => (
          <article className={`avatar-card ${avatar.is_active ? '' : 'disabled'}`} key={avatar.id}>
            <img src={mediaUrl(avatar.image_url)} alt={avatar.name_zh_cn} />
            <div><h4>{avatar.name_zh_cn}</h4><p>{avatar.name_en_us} · {avatar.name_ko_kr}</p><small>{avatar.code} · {avatar.byte_size} bytes</small></div>
            <label className="switch"><input type="checkbox" checked={avatar.is_active} onChange={() => toggle(avatar)} /><span /></label>
          </article>
        ))}</div>
        )}</PagedItems>}
        </LocalListTools>
      </PageState>
    </section>
  )
}

function Audit() {
  const [order, setOrder] = useListOrder()
  const [dates, setDates] = useState({})
  const [search, setSearch] = useState('')
  const [action, setAction] = useState('')
  const { resource, pager } = usePagedResource(api.audit, { q: search, action, ...order, ...dates })
  const rows = resource.data?.data ?? []
  return (
    <section className="panel full-panel">
      <div className="panel-heading"><div><span className="kicker">Immutable trail</span><h3>审计日志</h3><p>管理员高风险操作与敏感对象访问记录</p></div></div>
      <FilterBar search={search} setSearch={setSearch} placeholder="搜索操作、执行人、对象或追踪编号">
        <input aria-label="准确操作代码" placeholder="按准确操作代码筛选" value={action} onChange={(event) => setAction(event.target.value)} />
        <ListSortOptions order={order} onSort={setOrder} columns={[['date', '时间'], ['action', '操作'], ['actor', '执行人'], ['target', '对象']]} />
      </FilterBar>
      <DateRangeFilter label="操作日期" value={dates} onApply={setDates} />
      <PageState {...resource} empty={!rows.length} onRetry={resource.reload}>
        <div className="timeline">{rows.map((row) => (
          <div className="timeline-item" key={row.id}><i /><time>{formatDate(row.created_at)}</time><div><strong>{row.action}</strong><p>{row.actor_name ?? '系统管理员'} · {row.target_type ?? 'system'} {row.target_id ? row.target_id.slice(0, 8) : ''}</p></div><code>{row.trace_id?.slice(0, 18) ?? '—'}</code></div>
        ))}</div>
      </PageState>
      <ListPager {...pager} />
    </section>
  )
}

function EventLogPage() {
  const [order, setOrder] = useListOrder()
  const [dates, setDates] = useState({})
  const [level, setLevel] = useState('')
  const [days, setDays] = useState('7')
  const [authOnly, setAuthOnly] = useState(false)
  const [traceInput, setTraceInput] = useState('')
  const [traceId, setTraceId] = useState('')
  const [searchInput, setSearchInput] = useState('')
  const [search, setSearch] = useState('')
  const [cursors, setCursors] = useState([null])
  const cursor = cursors.at(-1)
  const resource = useResource(() => api.eventLog({ level, days, authOnly, traceId, q: search, ...cursor, ...order, ...dates }), [level, days, authOnly, traceId, search, cursor, order, dates])
  const rows = resource.data?.data ?? []
  const next = resource.data?.meta?.next
  const changeFilter = (setter, value) => { setter(value); setCursors([null]) }
  const submit = (event) => {
    event.preventDefault()
    const value = traceInput.trim()
    const term = searchInput.trim()
    if (value === traceId && term === search && !cursor) resource.reload()
    else {
      setSearch(term)
      changeFilter(setTraceId, value)
    }
  }
  return (
    <section className="panel full-panel">
      <div className="panel-heading"><div><span className="kicker">Event log</span><h3>事件日志</h3><p>查看 API 请求失败和服务异常，使用追踪编号定位具体请求。</p></div></div>
      <form className="filter-bar event-log-filters" onSubmit={submit}>
        <label className="search-box"><input aria-label="搜索事件日志" placeholder="来源、接口、错误代码或追踪编号" value={searchInput} onChange={(event) => setSearchInput(event.target.value)} maxLength={100} /></label>
        <label className="search-box"><input aria-label="追踪编号" placeholder="输入完整追踪编号" value={traceInput} onChange={(event) => setTraceInput(event.target.value)} maxLength={80} /></label>
        <button className="button secondary" type="submit">查询</button>
        <select aria-label="日志级别" value={level} onChange={(event) => changeFilter(setLevel, event.target.value)}>
          <option value="">全部级别</option><option value="error">错误</option><option value="warning">警告</option>
        </select>
        <select aria-label="时间范围" value={days} onChange={(event) => changeFilter(setDays, event.target.value)}>
          <option value="7">最近 7 天</option><option value="30">最近 30 天</option><option value="93">全部保留记录</option>
        </select>
        <label><input type="checkbox" checked={authOnly} onChange={(event) => changeFilter(setAuthOnly, event.target.checked)} /> 仅登录与注册</label>
      </form>
      <DateRangeFilter label="发生日期" value={dates} onApply={(value) => { setDates(value); setCursors([null]) }} />
      <PageState {...resource} empty={!rows.length} onRetry={resource.reload}>
        <div className="table-wrap event-log-table"><table>
          <thead><tr><SortHeader field="date" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>时间</SortHeader><SortHeader field="level" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>级别</SortHeader><SortHeader field="route" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>来源 / 接口</SortHeader><SortHeader field="code" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>错误代码</SortHeader><SortHeader field="trace" order={order} onSort={(key) => { setOrder(key); setCursors([null]) }}>追踪编号</SortHeader></tr></thead>
          <tbody>{rows.map((row) => (
            <tr key={row.id}>
              <td><time dateTime={row.occurred_at}>{formatDate(row.occurred_at, { precision: 'second' })}</time></td>
              <td>{row.level === 'error' ? '错误' : '警告'}</td>
              <td><strong>{row.source}</strong><br /><code>{[row.http_method, row.route].filter(Boolean).join(' ') || '—'}</code></td>
              <td><code>{row.status_code ? `${row.status_code} ` : ''}{row.code}</code>
                {row.exception_type && <details><summary>异常详情</summary><code>{row.exception_type}{row.sql_state ? ` · SQLSTATE ${row.sql_state}` : ''}</code>{row.fault_site && <p><code>{row.fault_site}</code></p>}</details>}
              </td>
              <td><code>{row.trace_id ?? '—'}</code></td>
            </tr>
          ))}</tbody>
        </table></div>
      </PageState>
      <nav className="grid-pager" aria-label="事件日志分页">
        <span className="grid-pager-count" aria-live="polite">{resource.loading ? '正在加载…' : `本页 ${rows.length} 条`}</span>
        <div className="grid-pager-controls">
          <button type="button" title="首页" aria-label="首页" disabled={!cursor || resource.loading} onClick={() => setCursors([null])}>
            <svg viewBox="0 0 16 16" aria-hidden="true"><path d="M4 3v10m8-10L7 8l5 5" /></svg>
          </button>
          <button type="button" title="上一页" aria-label="上一页" disabled={!cursor || resource.loading} onClick={() => setCursors(cursors.slice(0, -1))}>
            <svg viewBox="0 0 16 16" aria-hidden="true"><path d="m10 3-5 5 5 5" /></svg>
          </button>
          <span className="grid-pager-current" aria-current="page" aria-label={`第 ${cursors.length} 页`}>{cursors.length}</span>
          <button type="button" title="下一页" aria-label="下一页" disabled={!next || resource.loading} onClick={() => setCursors([...cursors, next])}>
            <svg viewBox="0 0 16 16" aria-hidden="true"><path d="m6 3 5 5-5 5" /></svg>
          </button>
        </div>
      </nav>
    </section>
  )
}

function Suggestions() {
  const [order, setOrder] = useListOrder()
  const [dates, setDates] = useState({})
  const dialog = useAdminDialog()
  const [search, setSearch] = useState('')
  const [unanswered, setUnanswered] = useState(false)
  const [busy, setBusy] = useState(null)
  const [notice, setNotice] = useState('')
  const { resource, pager } = usePagedResource(api.suggestions, { unanswered, q: search, ...order, ...dates })
  const rows = resource.data?.data ?? []
  const reply = async (id) => {
    const text = await dialog.prompt('每条建议可回复一次，请确认内容后发送')
    if (!text?.trim()) return
    setBusy(id)
    try {
      await api.replyToSuggestion(id, text)
      setNotice('回复已发送，用户会收到站内通知')
      if (unanswered && rows.length === 1 && pager.page > 1) pager.onPage(pager.page - 1)
      else resource.reload()
    } catch (error) { setNotice(error.message) }
    finally { setBusy(null) }
  }
  return <section className="panel full-panel">
    <div className="panel-heading"><div><h3>用户建议</h3><p>查看改进建议，每条建议可回复一次。</p></div></div>
    {notice && <div className="notice" role="status">{notice}</div>}
    <FilterBar search={search} setSearch={setSearch} placeholder="搜索用户、建议或回复"><label><input type="checkbox" checked={unanswered} onChange={(e) => setUnanswered(e.target.checked)} /> 仅待回复</label></FilterBar>
      <DateRangeFilter label="提交日期" value={dates} onApply={setDates} />
    <PageState {...resource} empty={!rows.length} onRetry={resource.reload}>
      <div className="table-wrap"><table>
        <thead><tr><SortHeader field="name" order={order} onSort={setOrder}>用户</SortHeader><SortHeader field="body" order={order} onSort={setOrder}>建议</SortHeader><SortHeader field="reply" order={order} onSort={setOrder}>回复</SortHeader><SortHeader field="date" order={order} onSort={setOrder}>提交时间</SortHeader><th>操作</th></tr></thead>
        <tbody>{rows.map((row) => <tr key={row.id}>
          <td>{row.nickname ?? row.user_id}</td><td className="suggestion-text">{row.body}</td>
          <td className="suggestion-text">{row.reply ?? '待回复'}</td><td>{formatDate(row.created_at)}</td>
          <td>{row.reply ? formatDate(row.replied_at) : <button className="button secondary" disabled={busy !== null} onClick={() => reply(row.id)}>回复一次</button>}</td>
        </tr>)}</tbody>
      </table></div>
    </PageState>
    <ListPager {...pager} />
  </section>
}

function Settings() {
  const [notice, setNotice] = useState('')
  const resource = useResource(api.featureFlags, [])
  const rows = resource.data?.data ?? []
  const toggle = async (flag) => {
    try {
      await api.updateFeatureFlag(flag.key, { enabled: !flag.enabled, actorUserId: null })
      setNotice(`${flag.key} 已${flag.enabled ? '关闭' : '开启'}`)
      resource.reload()
    } catch (error) { setNotice(error.message) }
  }
  return (
    <section className="panel full-panel">
      <div className="panel-heading"><div><span className="kicker">Feature control</span><h3>功能开关</h3><p>不发版控制灰度能力；不得在配置中保存密钥</p></div></div>
      {notice && <div className="notice" onClick={() => setNotice('')}>{notice}<span>×</span></div>}
      <PageState {...resource} empty={!rows.length} onRetry={resource.reload}>
        <LocalListTools rows={rows} columns={[['key', '功能名称'], ['updated_at', '更新时间'], ['enabled', '启用状态']]}
          searchFields={(row) => [row.key, row.description]} dateField="updated_at" dateLabel="更新日期">
          {(visible, key) => <PagedItems items={visible} key={key}>{(pageItems) => (
        <div className="settings-list">{pageItems.map((flag) => (
          <div className="setting-row" key={flag.key}><div className="setting-code">{flag.key.slice(0, 2).toUpperCase()}</div><div><strong>{flag.key}</strong><p>{flag.description || '暂无说明'}</p><small>版本 {flag.version} · {formatDate(flag.updated_at)}</small></div><label className="switch"><input type="checkbox" checked={flag.enabled} onChange={() => toggle(flag)} /><span /></label></div>
        ))}</div>
        )}</PagedItems>}
        </LocalListTools>
      </PageState>
    </section>
  )
}

const pages = { 'home-banners': HomeBanners, 'my-activity-filters': MyActivityFilters, 'member-levels': MemberLevels, 'web-guides': WebGuides, 'activity-series': ActivitySeries, 'content-filter': ContentFilterPage, 'emoji-assets': EmojiAssetManager, dashboard: Dashboard, users: Users, events: Events, messages: Messages, reports: Reports, suggestions: Suggestions, categories: Categories, regions: Regions, avatars: SystemAvatars, audit: Audit, 'event-log': EventLogPage, settings: Settings }

function AnnouncementDialog({ onClose }) {
  const [title, setTitle] = useState('')
  const [body, setBody] = useState('')
  const [status, setStatus] = useState('')
  const submit = async (event) => {
    event.preventDefault()
    setStatus('发送中…')
    try {
      const result = await api.announcement({ title, body, actorUserId: null })
      setStatus(`已发送给 ${result.data.recipients} 位用户`)
      setTimeout(onClose, 900)
    } catch (error) { setStatus(error.message) }
  }
  return (
    <div className="dialog-backdrop" onMouseDown={onClose}>
      <form className="dialog" onSubmit={submit} onMouseDown={(event) => event.stopPropagation()}>
        <div className="dialog-head"><div><span className="kicker">Broadcast</span><h3>发布站内公告</h3></div><button type="button" aria-label="关闭弹窗" onClick={onClose}>×</button></div>
        <label>公告标题<input required maxLength="160" value={title} onChange={(event) => setTitle(event.target.value)} /></label>
        <label>公告内容<textarea required maxLength="1000" rows="5" value={body} onChange={(event) => setBody(event.target.value)} /></label>
        {status && <p className="dialog-status">{status}</p>}
        <div className="dialog-actions"><button type="button" className="button ghost" onClick={onClose}>取消</button><button className="button primary">确认发布</button></div>
      </form>
    </div>
  )
}

function App() {
  const [active, setActive] = useState('dashboard')
  const [mobileNav, setMobileNav] = useState(false)
  const [announcement, setAnnouncement] = useState(false)
  const [pendingCovers, setPendingCovers] = useState(0)
  const [messageEventFilter, setMessageEventFilter] = useState(null)
  useEffect(() => {
    let live = true
    let latest = 0
    const load = async () => {
      const request = ++latest
      try {
        const result = await api.pendingEventCovers()
        if (live && request === latest) setPendingCovers(Number(result.data))
      } catch { /* Keep the last known count until the next refresh. */ }
    }
    load()
    const timer = window.setInterval(load, 60000)
    window.addEventListener('focus', load)
    window.addEventListener('pending-event-covers-changed', load)
    return () => {
      live = false
      window.clearInterval(timer)
      window.removeEventListener('focus', load)
      window.removeEventListener('pending-event-covers-changed', load)
    }
  }, [])
  const ActivePage = pages[active]
  const current = useMemo(() => navigation.find((item) => item.id === active), [active])
  const openEventMessages = (event) => {
    setMessageEventFilter({ id: event.id, title: event.title })
    setActive('messages')
    setMobileNav(false)
  }

  return (
    <div className="admin-shell">
      <aside className={mobileNav ? 'sidebar open' : 'sidebar'}>
        <div className="brand"><img className="brand-mark" src="/brand/logo.png" alt="" width="34" height="34" /><div><strong>搭木木</strong><span>管理控制台</span></div></div>
        <nav aria-label="主菜单">{navigation.map((item) => (
          <Fragment key={item.id}>
          {item.id === 'users' && <div className="nav-section-label">业务管理</div>}
          {item.id === 'categories' && <div className="nav-section-label">系统配置</div>}
          <button aria-current={active === item.id ? 'page' : undefined} className={active === item.id ? 'active' : ''} onClick={() => { if (item.id === 'messages') setMessageEventFilter(null); setActive(item.id); setMobileNav(false) }}>
            <AdminNavIcon name={['suggestions', 'content-filter'].includes(item.id) ? 'reports' : item.id === 'member-levels' ? 'users' : item.id === 'my-activity-filters' ? 'categories' : item.id} /><span>{item.label}</span>
            {item.id === 'events' && pendingCovers > 0 && <span className="cover-review-count" aria-label={`${pendingCovers} 张图片待审`}>{pendingCovers}</span>}
          </button>
          </Fragment>
        ))}</nav>
        <div className="sidebar-foot"><span className="health-dot" /><div><strong>API 已配置</strong><small>{API_BASE.replace(/^https?:\/\//, '')}</small></div></div>
      </aside>
      {mobileNav && <button className="nav-backdrop" aria-label="关闭菜单" onClick={() => setMobileNav(false)} />}
      <main className="main-panel">
        <header className="topbar">
          <div className="title-row"><button className="menu-button" aria-label="切换菜单" aria-expanded={mobileNav} onClick={() => setMobileNav(!mobileNav)}><AdminNavIcon name="menu" /></button><div><span className="breadcrumb">搭木木 / 运营管理</span><h1>{current.label}</h1></div></div>
          <div className="top-actions"><span className="today">{formatDate(new Date(), { precision: 'date', withWeekday: true })}</span><button className="announcement-button" onClick={() => setAnnouncement(true)}>发布公告</button><div className="admin-avatar">管</div></div>
        </header>
        <div className="page-content"><ActivePage pendingCovers={pendingCovers} onOpenMessages={openEventMessages} messageEventFilter={messageEventFilter} onClearMessageEventFilter={() => setMessageEventFilter(null)} /></div>
      </main>
      {announcement && <AnnouncementDialog onClose={() => setAnnouncement(false)} />}
    </div>
  )
}

export default App
