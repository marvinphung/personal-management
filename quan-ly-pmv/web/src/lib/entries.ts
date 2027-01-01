import { addDays, dayOf, formatDay, formatWall, parseWall, toWall, type EventTimes, type Occurrence } from './recurrence'

interface Meta {
  id: string
  user_id: string
  created_at: string
  updated_at: string
  client_modified_at: string
  mutation_id: string
  deleted_at: string | null
}
export interface CalendarEvent extends Meta, EventTimes { title: string; note: string | null; color: string }
/** Extra columns (person, debt, transaction links) are kept and sent back untouched. */
export interface Note extends Meta {
  title: string
  content: string
  is_pinned: boolean
  reminder_at: string | null
  person_id: string | null
  debt_id: string | null
  transaction_id: string | null
}
export type EventValues = Omit<CalendarEvent, keyof Meta | 'excluded_dates'>
export type EventOccurrence = Occurrence<CalendarEvent>
export interface Change { table: 'calendar_events' | 'notes'; data: CalendarEvent | Note }

export const COLORS: Record<string, { name: string; hex: string; dark?: boolean }> = {
  teal: { name: 'Xanh ngọc', hex: '#00796b' },
  blue: { name: 'Xanh dương', hex: '#1565c0' },
  green: { name: 'Xanh lá', hex: '#2e7d32' },
  yellow: { name: 'Vàng', hex: '#f9c74f', dark: true },
  orange: { name: 'Cam', hex: '#f4a261', dark: true },
  red: { name: 'Đỏ', hex: '#c62828' },
  purple: { name: 'Tím', hex: '#6a1b9a' },
  gray: { name: 'Xám', hex: '#546e7a' },
}

export const label = (o: EventOccurrence) => o.event.all_day
  ? o.event.title
  : `${o.event.title} (${formatWall(o.start).slice(11, 16)} - ${formatWall(o.end).slice(11, 16)})`

const fresh = (userId: string): Meta => {
  const now = new Date().toISOString()
  return {
    id: crypto.randomUUID(), user_id: userId, created_at: now, updated_at: now,
    client_modified_at: now, mutation_id: crypto.randomUUID(), deleted_at: null,
  }
}
const event = (data: CalendarEvent): Change => ({ table: 'calendar_events', data })
const note = (data: Note): Change => ({ table: 'notes', data })

export const createEvent = (userId: string, values: EventValues): Change[] =>
  [event({ ...fresh(userId), ...values, excluded_dates: [] })]

export const ruleChanged = (e: CalendarEvent, v: EventValues) =>
  e.repeat_freq !== v.repeat_freq || e.repeat_interval !== v.repeat_interval
  || e.repeat_until !== v.repeat_until || `${e.repeat_weekdays}` !== `${v.repeat_weekdays}`

/** True when saving to the whole series invalidates skipped dates. */
export const resetsExclusions = (o: EventOccurrence, v: EventValues) =>
  o.event.excluded_dates.length > 0
  && (formatDay(parseWall(v.starts_at)) !== formatDay(o.start) || ruleChanged(o.event, v))

/** The form edits one occurrence; the series moves by the same distance. */
export function updateAll(o: EventOccurrence, v: EventValues): Change[] {
  const start = parseWall(v.starts_at), length = parseWall(v.ends_at).getTime() - start.getTime()
  const days = (dayOf(start).getTime() - dayOf(o.start).getTime()) / 86_400_000
  const day = addDays(dayOf(parseWall(o.event.starts_at)), days)
  const moved = new Date(day.getTime() + start.getTime() - dayOf(start).getTime())
  return [event({
    ...o.event, ...v,
    starts_at: formatWall(moved), ends_at: formatWall(new Date(moved.getTime() + length)),
    excluded_dates: resetsExclusions(o, v) || v.repeat_freq === 'none' ? [] : o.event.excluded_dates,
  })]
}

const exclude = (o: EventOccurrence) =>
  event({ ...o.event, excluded_dates: [...new Set([...o.event.excluded_dates, formatDay(o.start)])] })

export const updateOne = (o: EventOccurrence, v: EventValues): Change[] => [
  exclude(o),
  ...createEvent(o.event.user_id, { ...v, repeat_freq: 'none', repeat_interval: 1, repeat_weekdays: [], repeat_until: null }),
]
export const deleteOne = (o: EventOccurrence): Change[] => [exclude(o)]
export const deleteEvent = (e: CalendarEvent): Change[] => [event({ ...e, deleted_at: new Date().toISOString() })]

export interface NoteValues { title: string; content: string; is_pinned: boolean; day: string }
export const noteDay = (n: Note) => formatDay(toWall(new Date(n.reminder_at!)))

export function saveNote(userId: string, existing: Note | null, v: NoteValues): Change[] {
  const title = (v.title.trim() || v.content.trim().split('\n')[0]!.trim()).slice(0, 200)
  const [y, m, d] = v.day.split('-').map(Number) as [number, number, number]
  const base: Note = existing ?? {
    ...fresh(userId), title, content: '', is_pinned: false, reminder_at: null,
    person_id: null, debt_id: null, transaction_id: null,
  }
  return [note({
    ...base, title, content: v.content, is_pinned: v.is_pinned,
    // Keep the original moment unless the day itself was changed.
    reminder_at: existing && noteDay(existing) === v.day ? existing.reminder_at : new Date(y, m - 1, d).toISOString(),
  })]
}
export const deleteNote = (n: Note): Change[] => [note({ ...n, deleted_at: new Date().toISOString() })]

export const notesOn = (notes: Note[], day: string) => notes
  .filter((n) => n.reminder_at && noteDay(n) === day)
  .sort((a, b) => Number(b.is_pinned) - Number(a.is_pinned) || a.created_at.localeCompare(b.created_at))
