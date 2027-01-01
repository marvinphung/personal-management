/**
 * Calendar values are wall-clock times without a zone, carried as UTC dates so
 * arithmetic never meets daylight saving. Mirrors calendar_models.dart; both run
 * the cases in quan-ly-pmv/calendar-fixtures/recurrence.json.
 */
export type Frequency = 'none' | 'daily' | 'weekly' | 'monthly' | 'yearly'
export interface EventTimes {
  all_day: boolean
  starts_at: string
  ends_at: string
  repeat_freq: Frequency
  repeat_interval: number
  repeat_weekdays: number[]
  repeat_until: string | null
  excluded_dates: string[]
}
export interface Occurrence<T extends EventTimes> { event: T; start: Date; end: Date }

const DAY = 86_400_000
export const parseWall = (v: string) => new Date(`${v.slice(0, 19)}Z`)
export const formatWall = (d: Date) => d.toISOString().slice(0, 19)
export const formatDay = (d: Date) => d.toISOString().slice(0, 10)
export const formatTime = (d: Date) => d.toISOString().slice(11, 16)
export const dayOf = (d: Date) => new Date(Math.floor(d.getTime() / DAY) * DAY)
export const addDays = (d: Date, n: number) => new Date(d.getTime() + n * DAY)
export const parseDay = (v: string) => new Date(`${v}T00:00:00Z`)
/** Same clock reading as the device shows now, as a wall value. */
export const toWall = (d: Date) => new Date(Date.UTC(
  d.getFullYear(), d.getMonth(), d.getDate(), d.getHours(), d.getMinutes(), d.getSeconds()))
/** Monday is 1, Sunday is 7. */
export const weekday = (d: Date) => d.getUTCDay() || 7

/** Occurrences overlapping the half-open window [from, to). */
export function expandEvent<T extends EventTimes>(event: T, from: Date, to: Date): Occurrence<T>[] {
  const start = parseWall(event.starts_at)
  const duration = parseWall(event.ends_at).getTime() - start.getTime()
  const first = dayOf(start), clock = start.getTime() - first.getTime()
  const { repeat_freq: freq, repeat_interval: interval } = event
  const until = event.repeat_until ? parseDay(event.repeat_until) : null
  const excluded = new Set(event.excluded_dates)
  const result: Occurrence<T>[] = []

  const add = (day: Date) => {
    if (day < first) return
    if (freq !== 'none' && ((until && day > until) || excluded.has(formatDay(day)))) return
    const a = new Date(day.getTime() + clock), b = new Date(a.getTime() + duration)
    if (a < to && (b > from || (duration === 0 && a >= from))) result.push({ event, start: a, end: b })
  }
  // Nothing starting before this day can still reach the window.
  const earliest = dayOf(new Date(from.getTime() - duration))
  const skip = (distance: number, step: number) => Math.max(0, Math.floor(distance / step))
  const daysFrom = (d: Date) => (earliest.getTime() - d.getTime()) / DAY

  if (freq === 'none') {
    add(first)
  } else if (freq === 'daily') {
    for (let k = skip(daysFrom(first), interval); ; k++) {
      const day = addDays(first, k * interval)
      if (day >= to) break
      add(day)
    }
  } else if (freq === 'weekly') {
    const monday = addDays(first, 1 - weekday(first))
    const weekdays = [...event.repeat_weekdays].sort()
    for (let k = skip(daysFrom(monday), 7 * interval); ; k++) {
      const week = addDays(monday, 7 * interval * k)
      if (week >= to) break
      for (const w of weekdays) add(addDays(week, w - 1))
    }
  } else {
    const step = freq === 'yearly' ? 12 * interval : interval
    const months = (earliest.getUTCFullYear() - first.getUTCFullYear()) * 12 + earliest.getUTCMonth() - first.getUTCMonth()
    for (let k = skip(months, step); ; k++) {
      const month = new Date(Date.UTC(first.getUTCFullYear(), first.getUTCMonth() + k * step))
      if (month >= to) break
      const day = new Date(month.getTime() + (first.getUTCDate() - 1) * DAY)
      // Months without this day are skipped instead of spilling over.
      if (day.getUTCMonth() === month.getUTCMonth()) add(day)
    }
  }
  return result
}

/** Keyed by yyyy-MM-dd. All-day entries come first, then by start time. */
export function groupByDay<T extends EventTimes & { title: string }>(events: T[], from: Date, to: Date) {
  const result = new Map<string, Occurrence<T>[]>()
  for (const event of events) for (const o of expandEvent(event, from, to)) {
    let day = dayOf(o.start)
    if (day < from) day = from
    do {
      const key = formatDay(day)
      result.set(key, [...(result.get(key) ?? []), o])
      day = addDays(day, 1)
    } while (day < o.end && day < to)
  }
  for (const list of result.values()) list.sort((a, b) =>
    Number(b.event.all_day) - Number(a.event.all_day)
    || a.start.getTime() - b.start.getTime()
    || a.event.title.localeCompare(b.event.title, 'vi'))
  return result
}

/** Reads a typed 24-hour time such as 19:30, 1930, 19h30 or 19; null when it is not one. */
export function parseTime(text: string): string | null {
  const m = /^(\d{1,2})(?:[:.hg](\d{2})?|(\d{2}))?$/i.exec(text.trim())
  if (!m || /[:.]$/.test(text.trim())) return null
  const hour = Number(m[1]), minute = Number(m[2] ?? m[3] ?? 0)
  return hour < 24 && minute < 60 ? `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}` : null
}
