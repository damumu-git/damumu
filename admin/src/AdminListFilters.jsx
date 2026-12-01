import { useState } from 'react'
import { inDateRange, matchesListSearch, orderedRows, useListOrder } from './admin-list-model.js'

export function SortHeader({ field, order, onSort, children }) {
  const active = order.sort === field
  return <th aria-sort={active ? order.direction === 'asc' ? 'ascending' : 'descending' : 'none'}>
    <button type="button" className="list-sort" onClick={() => onSort(field)}>
      {children} <span aria-hidden="true">{active ? order.direction === 'asc' ? '↑' : '↓' : '↕'}</span>
    </button>
  </th>
}

export function ListSortOptions({ columns, order, onSort }) {
  return <div className="list-sort-options" role="group" aria-label="排序">
    {columns.map(([field, label]) => <button type="button" className="list-sort"
      key={field} aria-pressed={order.sort === field} onClick={() => onSort(field)}>
      {label} {order.sort === field ? order.direction === 'asc' ? '↑' : '↓' : '↕'}
    </button>)}
  </div>
}

export function LocalListTools({ rows, columns, searchFields, dateField, dateLabel, children }) {
  const [search, setSearch] = useState('')
  const [dates, setDates] = useState({})
  const [order, setOrder] = useListOrder()
  const visible = orderedRows(rows.filter((row) =>
    matchesListSearch(search, ...searchFields(row)) &&
    (!dateField || inDateRange(row[dateField], dates))), order)
  return <>
    <div className="filter-bar">
      <label className="search-box"><input type="search" aria-label="搜索列表" placeholder="输入关键词"
        value={search} onChange={(event) => setSearch(event.target.value)} /></label>
      {columns.length > 0 && <ListSortOptions columns={columns} order={order} onSort={setOrder} />}
    </div>
    {dateField && <DateRangeFilter label={dateLabel} value={dates} onApply={setDates} />}
    {children(visible, JSON.stringify([search, dates, order]), order, setOrder)}
  </>
}

export function DateRangeFilter({ label = '日期', value, onApply }) {
  const [draft, setDraft] = useState(value)
  return <details className="admin-date-filter">
    <summary>筛选 · 详细查询{value.dateFrom || value.dateTo ? '（已应用）' : ''}</summary>
    <form className="filter-bar" onSubmit={(event) => {
      event.preventDefault()
      onApply(draft)
    }}>
      <label>{label}起始<input type="date" value={draft.dateFrom ?? ''} max={draft.dateTo || undefined}
        onChange={(event) => setDraft({ ...draft, dateFrom: event.target.value })} /></label>
      <label>{label}截止<input type="date" value={draft.dateTo ?? ''} min={draft.dateFrom || undefined}
        onChange={(event) => setDraft({ ...draft, dateTo: event.target.value })} /></label>
      <button className="button secondary" type="submit">查询</button>
      <button className="button ghost" type="button" onClick={() => { setDraft({}); onApply({}) }}>清除日期</button>
    </form>
  </details>
}
