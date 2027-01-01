import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { canMoveAll, createEvent, deleteOne, label, moveAll, moveNote, moveOne, noteDay, notesOn, resetsExclusions, saveNote, updateAll, updateOne, type CalendarEvent, type EventValues, type Note } from './entries'
import { expandEvent, formatWall, groupByDay, parseDay, type EventTimes, parseTime } from './recurrence'

interface Case { name: string; event: EventTimes; from: string; to: string; expected: string[][] }
const cases: Case[] = JSON.parse(readFileSync(new URL('../../../calendar-fixtures/recurrence.json', import.meta.url), 'utf8'))
describe('shared recurrence cases', () => {
  it.each(cases)('$name', (c) => {
    expect(expandEvent(c.event, parseDay(c.from), parseDay(c.to)).map((o) => [formatWall(o.start), formatWall(o.end)])).toEqual(c.expected)
  })
})

const weekly: EventValues = {
  title: 'Họp', note: null, color: 'teal', all_day: false, starts_at: '2027-01-05T09:00:00', ends_at: '2027-01-05T10:00:00',
  repeat_freq: 'weekly', repeat_interval: 1, repeat_weekdays: [2], repeat_until: null,
}
const from = parseDay('2027-01-01'), to = parseDay('2027-02-01')
const series = createEvent('u', weekly)[0]!.data as CalendarEvent
const labels = (events: CalendarEvent[]) => events.flatMap((e) => expandEvent(e, from, to))
  .sort((a, b) => a.start.getTime() - b.start.getTime()).map((o) => `${o.start.getUTCDate()} ${label(o)}`)

describe('editing a series', () => {
  it('changes one occurrence only', () => {
    const second = expandEvent(series, from, to)[1]!
    const changes = updateOne(second, { ...weekly, title: 'Dời', starts_at: '2027-01-13T14:00:00', ends_at: '2027-01-13T15:00:00' })
    expect(labels(changes.map((c) => c.data as CalendarEvent))).toEqual([
      '5 Họp (09:00 - 10:00)', '13 Dời (14:00 - 15:00)', '19 Họp (09:00 - 10:00)', '26 Họp (09:00 - 10:00)'])
  })
  it('keeps deleted dates when only the time changes', () => {
    const cut = deleteOne(expandEvent(series, from, to)[1]!)[0]!.data as CalendarEvent
    const o = expandEvent(cut, from, to)[1]!
    const values = { ...weekly, starts_at: '2027-01-19T11:00:00', ends_at: '2027-01-19T12:30:00' }
    expect(labels([updateAll(o, values)[0]!.data as CalendarEvent])).toEqual(['5 Họp (11:00 - 12:30)', '19 Họp (11:00 - 12:30)', '26 Họp (11:00 - 12:30)'])
    expect(resetsExclusions(o, { ...values, starts_at: '2027-01-20T11:00:00' })).toBe(true)
  })
})

it('sorts a day: all-day first, then by time', () => {
  const at = (title: string, h: number) => ({ ...series, title, repeat_freq: 'none' as const, repeat_weekdays: [], starts_at: `2027-01-05T${h}:00:00`, ends_at: `2027-01-05T${h + 1}:00:00` })
  const holiday = { ...at('Lễ', 10), all_day: true, starts_at: '2027-01-05T00:00:00', ends_at: '2027-01-06T00:00:00' }
  const days = groupByDay([at('Tối', 19), at('Sáng', 10), holiday], from, to)
  expect(days.get('2027-01-05')!.map((o) => o.event.title)).toEqual(['Lễ', 'Sáng', 'Tối'])
  expect(days.has('2027-01-06')).toBe(false)
})

describe('notes', () => {
  const base = { title: 'A', content: 'x', is_pinned: false, day: '2027-01-05' }
  const note = saveNote('u', null, base)[0]!.data as Note
  it('uses the chosen local day and the first content line as title', () => {
    expect(noteDay(note)).toBe('2027-01-05')
    expect(saveNote('u', null, { ...base, title: ' ', content: '\nMột\nHai' })[0]!.data.title).toBe('Một')
  })
  it('keeps links and the original moment when edited', () => {
    const linked = { ...note, person_id: 'p', debt_id: 'd', transaction_id: 't', reminder_at: new Date(2027, 0, 5, 15).toISOString() }
    expect(saveNote('u', linked, { ...base, title: 'B' })[0]!.data).toEqual({ ...linked, title: 'B' })
  })
  it('puts pinned notes first', () => {
    const pinned = { ...note, title: 'P', is_pinned: true, created_at: '2099-01-01' }
    expect(notesOn([note, pinned, { ...note, reminder_at: null }], '2027-01-05').map((n) => n.title)).toEqual(['P', 'A'])
  })
})

it('reads the shared typed times', () => {
  const times = JSON.parse(readFileSync(new URL('../../../calendar-fixtures/time-input.json', import.meta.url), 'utf8'))
  for (const [text, time] of Object.entries(times.valid)) expect(parseTime(text), text).toBe(time)
  for (const text of times.invalid) expect(parseTime(text), text).toBeNull()
})

describe('moving to another day', () => {
  const shown = (e: CalendarEvent) => expandEvent(e, from, to)
  it('moves one occurrence and leaves the rest', () => {
    const changes = moveOne(shown(series)[1]!, 2)
    expect(labels(changes.map((c) => c.data as CalendarEvent))).toEqual([
      '5 Họp (09:00 - 10:00)', '14 Họp (09:00 - 10:00)', '19 Họp (09:00 - 10:00)', '26 Họp (09:00 - 10:00)'])
  })
  it('moves a series with its weekdays, end and skipped dates', () => {
    const e = { ...series, repeat_weekdays: [2, 7], repeat_until: '2027-01-20', excluded_dates: ['2027-01-12'] }
    const moved = moveAll(shown(e)[1]!, 1)[0]!.data as CalendarEvent
    expect(shown(moved).map((o) => o.start.getUTCDate())).toEqual([6, 11, 18, 20])
    expect(moved).toMatchObject({ repeat_weekdays: [1, 3], repeat_until: '2027-01-21', excluded_dates: ['2027-01-13'] })
  })
  it('moves a series as one only when every date can follow', () => {
    const can = (repeat_freq: EventValues['repeat_freq'], repeat_interval: number, repeat_weekdays: number[], days: number) =>
      canMoveAll(shown({ ...series, repeat_freq, repeat_interval, repeat_weekdays })[0]!, days)
    expect([can('weekly', 2, [2, 7], 1), can('weekly', 2, [2, 7], -2), can('monthly', 1, [], 27), can('yearly', 1, [], -5), can('yearly', 1, [], 365)]).toEqual(Array(5).fill(false))
    expect([can('weekly', 2, [2, 4], 1), can('weekly', 2, [2], 9), can('weekly', 1, [2, 7], 1), can('daily', 3, [], 40), can('monthly', 1, [], 26)]).toEqual(Array(5).fill(true))
  })
  it('keeps the clock time of a note', () => {
    const n = saveNote('u', null, { title: 'A', content: '', is_pinned: false, day: '2027-01-31' })[0]!.data as Note
    const moved = moveNote({ ...n, reminder_at: new Date(2027, 0, 31, 14, 30).toISOString() }, '2027-02-01')[0]!.data as Note
    expect(new Date(moved.reminder_at!)).toEqual(new Date(2027, 1, 1, 14, 30))
  })
})
