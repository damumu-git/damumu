import { useState } from 'react'
import { formatDate } from './admin-date.js'

export function useListOrder() {
  const [order, setOrder] = useState({})
  return [order, (key) => setOrder((previous) => ({
    sort: key,
    direction: previous.sort !== key || previous.direction === 'desc' ? 'asc' : 'desc',
  }))]
}

export function matchesListSearch(query, ...values) {
  const term = query.trim().toLocaleLowerCase()
  return !term || values.filter((value) => value != null).join(' ').toLocaleLowerCase().includes(term)
}

export function orderedRows(rows, order) {
  if (!order.sort) return rows
  const direction = order.direction === 'asc' ? 1 : -1
  return [...rows].sort((a, b) => {
    const left = a[order.sort]
    const right = b[order.sort]
    if (left == null) return right == null ? 0 : 1
    if (right == null) return -1
    const comparison = typeof left === 'number' && typeof right === 'number'
      ? left - right
      : String(left).localeCompare(String(right), 'zh-CN', { numeric: true })
    return comparison * direction
  })
}

export function inDateRange(value, dates) {
  if (!dates.dateFrom && !dates.dateTo) return true
  const date = formatDate(value, { precision: 'date' })
  return date !== '—' &&
    (!dates.dateFrom || date >= dates.dateFrom) && (!dates.dateTo || date <= dates.dateTo)
}
