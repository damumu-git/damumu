import { useState } from 'react'
import { inDateRange, matchesListSearch, orderedRows, useListOrder } from './admin-list-model.js'

function SortArrow({ direction }) {
  return <svg className="list-sort-arrow" viewBox="0 0 16 16" aria-hidden="true" focusable="false">
    <path d={direction === 'desc' ? 'M8 3.5v9m-3.5-3.5L8 12.5 11.5 9' : 'M8 12.5v-9M4.5 7 8 3.5 11.5 7'} />
  </svg>
}

export function SortHeader({ field, order, onSort, children }) {
  const direction = order.sort === field ? order.direction : null
  const ariaSort = direction === 'asc' ? 'ascending' : direction === 'desc' ? 'descending' : undefined
  return <th scope="col" className="sortable-header" aria-sort={ariaSort}>
    <button type="button" className="sortable-header-button" onClick={() => onSort(field)}>
      <span>{children}</span>
      <SortArrow direction={direction} />
    </button>
  </th>
}

export function ListSortOptions({ columns, order, onSort }) {
  return <div className="list-sort-options" role="group" aria-label="排序">
    {columns.map(([field, label]) => {
      const direction = order.sort === field ? order.direction : null
      return <button type="button" className="list-sort" key={field} aria-pressed={Boolean(direction)}
        aria-label={direction ? `${label}，${direction === 'asc' ? '升序' : '降序'}` : label}
        onClick={() => onSort(field)}>
        {label}{direction && <SortArrow direction={direction} />}
      </button>
    })}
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
  const { dateFrom, dateTo } = value
  const applied = dateFrom && dateTo ? `${dateFrom} 至 ${dateTo}`
    : dateFrom ? `${dateFrom} 起` : dateTo ? `截至 ${dateTo}` : null
  return <details className="admin-date-filter">
    <summary>筛选 · 详细查询{applied && ` · ${applied}`}</summary>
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
