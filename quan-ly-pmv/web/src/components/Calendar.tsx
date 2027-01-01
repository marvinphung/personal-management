import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { COLORS, label, notesOn, type CalendarEvent, type EventOccurrence, type Note } from '../lib/entries'
import { addDays, dayOf, formatDay, groupByDay, parseDay, toWall, weekday } from '../lib/recurrence'
import { load, Locked } from '../lib/api'
import { EntryDialog } from './EntryDialog'

const WEEKDAYS = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']
const MAX_IN_CELL = 3
const monthOf = (d: Date, offset = 0) => new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + offset))
const today = () => dayOf(toWall(new Date()))
const longDay = new Intl.DateTimeFormat('vi', { weekday: 'long', day: 'numeric', month: 'numeric', timeZone: 'UTC' })
type Open = { day: string; asNote: boolean; event?: EventOccurrence; note?: Note }

export function Calendar() {
  const [userId, setUserId] = useState('')
  const [events, setEvents] = useState<CalendarEvent[]>([])
  const [notes, setNotes] = useState<Note[]>([])
  const [loaded, setLoaded] = useState(false)
  const [error, setError] = useState('')
  const [locked, setLocked] = useState(false)
  const [selected, setSelected] = useState(() => formatDay(today()))
  const [month, setMonth] = useState(() => monthOf(today()))
  const [open, setOpen] = useState<Open | null>(null)
  const request = useRef(0)

  const refresh = useCallback(async () => {
    const id = ++request.current
    try {
      const data = await load()
      if (id !== request.current) return
      setUserId(data.user_id)
      setEvents(data.events)
      setNotes(data.notes)
      setLoaded(true)
      setError('')
      setLocked(false)
    } catch (e) {
      if (id !== request.current) return
      setLocked(e instanceof Locked)
      setError((e as Error).message)
    }
  }, [])

  useEffect(() => {
    void refresh()
    const visible = () => { if (!document.hidden) void refresh() }
    const timer = setInterval(visible, 30_000)
    document.addEventListener('visibilitychange', visible)
    window.addEventListener('online', visible)
    return () => {
      request.current++
      clearInterval(timer)
      document.removeEventListener('visibilitychange', visible)
      window.removeEventListener('online', visible)
    }
  }, [refresh])

  const go = useCallback((day: Date) => { setMonth(monthOf(day)); setSelected(formatDay(day)) }, [])
  const move = useCallback((offset: number) => {
    const next = monthOf(month, offset), now = today()
    go(monthOf(now).getTime() === next.getTime() ? now : next)
  }, [go, month])

  useEffect(() => {
    if (open || !userId) return
    const press = (e: KeyboardEvent) => {
      if (e.ctrlKey || e.metaKey || e.altKey) return
      const action = {
        arrowleft: () => move(-1), arrowright: () => move(1), t: () => go(today()),
        n: () => setOpen({ day: selected, asNote: false }), g: () => setOpen({ day: selected, asNote: true }),
      }[e.key.toLowerCase()]
      if (action) { e.preventDefault(); action() }
    }
    window.addEventListener('keydown', press)
    return () => window.removeEventListener('keydown', press)
  }, [go, move, open, selected, userId])

  const days = useMemo(() => groupByDay(events, month, monthOf(month, 1)), [events, month])
  const first = addDays(month, 1 - weekday(month))
  const weeks = Math.ceil((monthOf(month, 1).getTime() - first.getTime()) / 86_400_000 / 7)
  const dayEvents = days.get(selected) ?? [], dayNotes = notesOn(notes, selected)
  const now = formatDay(today())

  return (
    <div className="app">
      <header>
        <h1>Tháng {month.getUTCMonth() + 1}, {month.getUTCFullYear()}</h1>
        <button onClick={() => move(-1)} aria-label="Tháng trước" title="Tháng trước (←)">‹</button>
        <button onClick={() => move(1)} aria-label="Tháng sau" title="Tháng sau (→)">›</button>
        <button onClick={() => go(today())} title="Về hôm nay (T)">Hôm nay</button>
        <span className="status" role="status">
          {error ? <>{error} <button onClick={() => locked ? location.reload() : void refresh()}>{locked ? 'Nhập mật khẩu' : 'Thử lại'}</button></> : !loaded && 'Đang tải…'}
        </span>
        <form method="post" action="/lock"><button>Khóa</button></form>
      </header>
      <main>
        <section className="month" aria-label="Lịch tháng">
          <div className="weekdays">{WEEKDAYS.map((w) => <span key={w}>{w}</span>)}</div>
          <div className="grid" data-weeks={weeks}>
            {Array.from({ length: weeks * 7 }, (_, i) => {
              const date = addDays(first, i), key = formatDay(date)
              if (date.getUTCMonth() !== month.getUTCMonth()) return <span key={key} className="blank" />
              const list = days.get(key) ?? [], shown = list.length > MAX_IN_CELL ? MAX_IN_CELL - 1 : list.length
              const load = list.length === 0 ? 0 : list.length <= 2 ? 1 : list.length <= 5 ? 2 : 3
              return (
                <button
                  key={key} className={`day load${load}${list.length <= 2 ? ' roomy' : ''}`} aria-pressed={key === selected}
                  aria-current={key === now ? 'date' : undefined}
                  aria-label={`${longDay.format(date)}, ${list.length} sự kiện`}
                  onClick={() => setSelected(key)} onDoubleClick={() => userId && setOpen({ day: key, asNote: false })}
                >
                  <b>{date.getUTCDate()}</b>
                  {list.slice(0, shown).map((o) => (
                    <span key={o.event.id + o.start.getTime()} className={`chip c-${o.event.color in COLORS ? o.event.color : 'teal'}`}>{label(o)}</span>
                  ))}
                  {list.length > shown && <small>+{list.length - shown}</small>}
                </button>
              )
            })}
          </div>
        </section>
        <aside aria-label="Chi tiết ngày">
          <h2>{longDay.format(parseDay(selected))}</h2>
          <div className="columns">
            <section>
              <div className="head"><h3>Sự kiện</h3>
                <button aria-label="Thêm sự kiện" title="Thêm sự kiện (N)" disabled={!userId} onClick={() => setOpen({ day: selected, asNote: false })}>+</button></div>
              <ul>
                {dayEvents.map((o) => (
                  <li key={o.event.id + o.start.getTime()}>
                    <button onClick={() => setOpen({ day: selected, asNote: false, event: o })}>
                      <i className={`bar c-${o.event.color in COLORS ? o.event.color : 'teal'}`} />{label(o)}
                    </button>
                  </li>
                ))}
              </ul>
              {loaded && !dayEvents.length && <p>Không có sự kiện</p>}
            </section>
            <section>
              <div className="head"><h3>Ghi chú</h3>
                <button aria-label="Thêm ghi chú" title="Thêm ghi chú (G)" disabled={!userId} onClick={() => setOpen({ day: selected, asNote: true })}>+</button></div>
              <ul>
                {dayNotes.map((n) => (
                  <li key={n.id}>
                    <button onClick={() => setOpen({ day: selected, asNote: true, note: n })}>
                      {n.is_pinned && <span aria-label="Đã ghim">📌</span>}{n.title}
                    </button>
                  </li>
                ))}
              </ul>
              {loaded && !dayNotes.length && <p>Không có ghi chú</p>}
            </section>
          </div>
        </aside>
      </main>
      {open && userId && <EntryDialog {...open} userId={userId} onClose={() => setOpen(null)} onChanged={refresh} />}
    </div>
  )
}
