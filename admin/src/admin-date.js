const timeZone = 'Asia/Seoul'
const calendarDate = new Intl.DateTimeFormat('sv-SE', {
  timeZone, year: 'numeric', month: '2-digit', day: '2-digit',
})
const clockOptions = { timeZone, hourCycle: 'h23', hour: '2-digit', minute: '2-digit' }
const minuteClock = new Intl.DateTimeFormat('en-GB', clockOptions)
const secondClock = new Intl.DateTimeFormat('en-GB', { ...clockOptions, second: '2-digit' })
const weekday = new Intl.DateTimeFormat('zh-CN', { timeZone, weekday: 'short' })

export function formatDate(value, { precision = 'minute', withWeekday = false } = {}) {
  if (value == null || value === '') return '—'
  const instant = new Date(value)
  if (!Number.isFinite(instant.getTime())) return '—'

  const dateOnly = typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)
  if (dateOnly && instant.toISOString().slice(0, 10) !== value) return '—'
  const date = dateOnly ? value : calendarDate.format(instant).padStart(10, '0')
  const label = withWeekday ? `${date} ${weekday.format(instant)}` : date
  if (precision === 'date' || dateOnly) return label
  const clock = precision === 'second' ? secondClock : minuteClock
  return `${label} ${clock.format(instant)}`
}
