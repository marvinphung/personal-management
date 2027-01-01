import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { canMoveAll, COLORS, label, moveAll, moveNote, moveOne, notesOn, type Change, type CalendarEvent, type EventOccurrence, type Note } from '../lib/entries'
import { addDays, dayOf, formatDay, groupByDay, parseDay, toWall, weekday } from '../lib/recurrence'
import { apply, load, Locked, operation } from '../lib/api'
import { EntryDialog } from './EntryDialog'
import { MoveDialog } from './MoveDialog'
import { useDayDrag, type Dragged } from './useDayDrag'

const WEEKDAYS = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']
const MAX_IN_CELL = 3
const monthOf = (d: Date, offset = 0) => new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + offset))
const today = () => dayOf(toWall(new Date()))
const longDay = new Intl.DateTimeFormat('vi', { weekday: 'long', day: 'numeric', month: 'numeric', timeZone: 'UTC' })
const color = (o: EventOccurrence) => `c-${o.event.color in COLORS ? o.event.color : 'teal'}`
const tint = (d: Dragged) => d.event ? color(d.event) : d.note.is_pinned ? 'c-red' : 'c-teal'
/** White on the red chip, where the emoji would vanish. */
const Pin = () => <svg className="pin" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M16 9V4h1a1 1 0 0 0 0-2H7a1 1 0 0 0 0 2h1v5a3 3 0 0 1-3 3v2h6v7l1 1 1-1v-7h6v-2a3 3 0 0 1-3-3z" /></svg>
const distance = (from: string, to: string) => (parseDay(to).getTime() - parseDay(from).getTime()) / 86_400_000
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
  const [asking, setAsking] = useState<{ event: EventOccurrence; from: string; to: string } | null>(null)
  const [moving, setMoving] = useState(false)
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

  async function save(changes: Change[], day: string) {
    const before = { events, notes }
    const merge = <T extends { id: string }>(list: T[], table: Change['table']) => {
      const next = changes.filter((c) => c.table === table).map((c) => c.data as unknown as T)
      return [...list.filter((r) => !next.some((n) => n.id === r.id)), ...next]
    }
    // Show the move at once; an older download must not undo it on screen.
    request.current++
    setMoving(true)
    setEvents(merge(events, 'calendar_events'))
    setNotes(merge(notes, 'notes'))
    go(parseDay(day))
    let failed = ''
    try {
      await apply(operation(changes))
    } catch (e) {
      failed = (e as Error).message
      setEvents(before.events)
      setNotes(before.notes)
    }
    await refresh()
    if (failed) setError(failed)
    setMoving(false)
  }

  function drop(item: Dragged, day: string) {
    if (item.day === day) return
    if (item.note) return void save(moveNote(item.note, day), day)
    if (item.event.event.repeat_freq !== 'none') return setAsking({ event: item.event, from: item.day, to: day })
    void save(moveAll(item.event, distance(item.day, day)), day)
  }
  const { drag, start } = useDayDrag(drop, (offset) => setMonth((m) => monthOf(m, offset)))
  const canDrag = !!userId && !moving

  useEffect(() => {
    if (open || asking || !userId) return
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
  }, [asking, go, move, open, selected, userId])

  const days = useMemo(() => groupByDay(events, month, monthOf(month, 1)), [events, month])
  const pinned = useMemo(() => notes.filter((n) => n.is_pinned), [notes])
  const first = addDays(month, 1 - weekday(month))
  const weeks = Math.ceil((monthOf(month, 1).getTime() - first.getTime()) / 86_400_000 / 7)
  const dayEvents = days.get(selected) ?? [], dayNotes = notesOn(notes, selected)
  const now = formatDay(today())

  return (
    <div className={drag ? 'app dragging' : 'app'}>
      <header>
        <h1>Tháng {month.getUTCMonth() + 1}, {month.getUTCFullYear()}</h1>
        <button data-turn="-1" onClick={() => move(-1)} aria-label="Tháng trước" title="Tháng trước (←)">‹</button>
        <button data-turn="1" onClick={() => move(1)} aria-label="Tháng sau" title="Tháng sau (→)">›</button>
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
              const list = days.get(key) ?? []
              const items: Dragged[] = [
                ...notesOn(pinned, key).map((note) => ({ day: key, note })), ...list.map((event) => ({ day: key, event }))]
              const shown = items.slice(0, items.length > MAX_IN_CELL ? MAX_IN_CELL - 1 : MAX_IN_CELL)
              const load = list.length === 0 ? 0 : list.length <= 2 ? 1 : list.length <= 5 ? 2 : 3
              return (
                <button
                  key={key} className={`day load${load}${items.length <= 2 ? ' roomy' : ''}${drag?.over === key ? ' over' : ''}`} data-day={key} aria-pressed={key === selected}
                  aria-current={key === now ? 'date' : undefined}
                  aria-label={`${longDay.format(date)}, ${list.length} sự kiện${items.length > list.length ? `, ${items.length - list.length} ghi chú ghim` : ''}`}
                  onPointerDown={(e) => {
                    // Firefox reports presses inside a button on the button itself, so find the chip by position.
                    const i = [...e.currentTarget.querySelectorAll('.chip')].findIndex((c) => {
                      const r = c.getBoundingClientRect()
                      return e.clientY >= r.top && e.clientY < r.bottom && e.clientX >= r.left && e.clientX < r.right
                    })
                    if (canDrag) start(e, shown[i])
                  }}
                  onClick={() => setSelected(key)} onDoubleClick={() => userId && setOpen({ day: key, asNote: false })}
                >
                  <b>{date.getUTCDate()}</b>
                  {shown.map((d) => d.event
                    ? <span key={d.event.event.id + d.event.start.getTime()} className={`chip ${tint(d)}`}>{label(d.event)}</span>
                    : <span key={d.note.id} className={`chip ${tint(d)}`}><Pin />{d.note.title}</span>)}
                  {items.length > shown.length && <small>+{items.length - shown.length}</small>}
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
                    <button
                      onPointerDown={(e) => { if (canDrag) start(e, { day: selected, event: o }) }}
                      onClick={() => setOpen({ day: selected, asNote: false, event: o })}
                    >
                      <i className={`bar ${color(o)}`} />{label(o)}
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
                    <button
                      className={n.is_pinned ? 'pinned' : undefined}
                      onPointerDown={(e) => { if (canDrag) start(e, { day: selected, note: n }) }}
                      onClick={() => setOpen({ day: selected, asNote: true, note: n })}
                    >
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
      {drag && <div className={`ghost ${tint(drag.item)}`} style={{ left: drag.x, top: drag.y }}>
        {drag.item.event ? label(drag.item.event) : drag.item.note!.title}</div>}
      {asking && <MoveDialog
        title={asking.event.event.title} day={longDay.format(parseDay(asking.to))}
        canAll={canMoveAll(asking.event, distance(asking.from, asking.to))} onClose={() => setAsking(null)}
        onPick={(all) => {
          const days = distance(asking.from, asking.to)
          setAsking(null)
          void save(all ? moveAll(asking.event, days) : moveOne(asking.event, days), asking.to)
        }}
      />}
      {open && userId && <EntryDialog {...open} userId={userId} onClose={() => setOpen(null)} onChanged={refresh} />}
    </div>
  )
}
