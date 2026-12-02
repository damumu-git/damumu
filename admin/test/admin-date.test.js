import assert from 'node:assert/strict'
import { test } from 'node:test'
import { formatDate } from '../src/admin-date.js'
import { inDateRange } from '../src/admin-list-model.js'

test('includes the year on both sides of the Korean New Year', () => {
  assert.equal(formatDate('2026-12-31T14:59:59Z'), '2026-12-31 23:59')
  assert.equal(formatDate('2026-12-31T15:00:05Z'), '2027-01-01 00:00')
  assert.equal(formatDate('2026-12-31T15:00:05Z', { precision: 'second' }), '2027-01-01 00:00:05')
  assert.equal(formatDate('2027-01-01T00:00:05+09:00', { precision: 'date', withWeekday: true }), '2027-01-01 周五')
})

test('preserves date-only values and safely displays absent or invalid dates', () => {
  assert.equal(formatDate('2026-12-31'), '2026-12-31')
  for (const value of [null, undefined, '', 'invalid', '2026-02-30']) {
    assert.equal(formatDate(value), '—')
  }
})

test('filters using the same calendar date as the displayed timestamp', () => {
  const range = { dateFrom: '2027-01-01', dateTo: '2027-01-01' }
  assert.equal(inDateRange('2026-12-31T14:59:59Z', range), false)
  assert.equal(inDateRange('2026-12-31T15:00:00Z', range), true)
  assert.equal(inDateRange('2027-01-01T15:00:00Z', range), false)
  assert.equal(inDateRange('invalid', range), false)
})
