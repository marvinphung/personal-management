import { useEffect, useRef, useState } from 'react'
import {
  COLORS, createEvent, deleteEvent, deleteNote, deleteOne, noteDay, resetsExclusions, ruleChanged, saveNote,
  updateAll, updateOne, type Change, type EventOccurrence, type EventValues, type Note,
} from '../lib/entries'
import { addDays, formatDay, formatTime, parseDay, parseWall, toWall, weekday, type Frequency } from '../lib/recurrence'
import { apply, operation, type Operation } from '../lib/api'
import { TimeInput } from './TimeInput'

const WEEKDAYS = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']
const REPEATS: [Frequency, string, string][] = [
  ['none', 'Không', ''], ['daily', 'Hằng ngày', 'ngày'], ['weekly', 'Hằng tuần', 'tuần'],
  ['monthly', 'Hằng tháng', 'tháng'], ['yearly', 'Hằng năm', 'năm'],
]
const COLOR_KEY = 'pmv.calendar.color'
interface Props {
  userId: string
  day: string
  asNote: boolean
  event?: EventOccurrence
  note?: Note
  onClose: () => void
  onChanged: () => Promise<void>
}

function initial({ day, event: o, note }: Props) {
  const now = toWall(new Date())
  // Today starts at the next full hour; other days start at 09:00.
  const start = o?.start ?? new Date(parseDay(day).getTime() + (formatDay(now) === day ? now.getUTCHours() + 1 : 9) * 3_600_000)
  const end = o?.end ?? new Date(start.getTime() + 3_600_000)
  const e = o?.event, saved = localStorage.getItem(COLOR_KEY) ?? ''
  return {
    title: e?.title ?? note?.title ?? '',
    allDay: e?.all_day ?? false,
    startDay: formatDay(start), startTime: formatTime(start), startWrong: false, endWrong: false,
    // The form shows the last included day for all-day events.
    endDay: formatDay(e?.all_day ? addDays(end, -1) : end), endTime: formatTime(end),
    color: e?.color ?? (saved in COLORS ? saved : 'teal'),
    freq: e?.repeat_freq ?? 'none' as Frequency,
    interval: e?.repeat_interval ?? 1,
    weekdays: e?.repeat_weekdays ?? [],
    until: e?.repeat_until ?? '',
    eventNote: e?.note ?? '',
    content: note?.content ?? '', pinned: note?.is_pinned ?? false, noteDay: note ? noteDay(note) : day,
  }
}
type Form = ReturnType<typeof initial>

function eventValues(f: Form): EventValues {
  return {
    title: f.title.trim(), note: f.eventNote.trim() || null, color: f.color, all_day: f.allDay,
    starts_at: `${f.startDay}T${f.allDay ? '00:00' : f.startTime}:00`,
    ends_at: f.allDay ? `${formatDay(addDays(parseDay(f.endDay), 1))}T00:00:00` : `${f.endDay}T${f.endTime}:00`,
    repeat_freq: f.freq,
    repeat_interval: f.freq === 'none' ? 1 : f.interval,
    repeat_weekdays: f.freq === 'weekly' ? [...f.weekdays].sort() : [],
    repeat_until: f.freq === 'none' ? null : f.until || null,
  }
}
function timeProblem(f: Form) {
  if (!f.startDay || !f.endDay) return 'Chọn đủ ngày.'
  if (!f.allDay && (f.startWrong || f.endWrong)) return 'Giờ phải từ 00:00 đến 23:59, ví dụ 19:30.'
  if (`${f.endDay}${f.allDay ? '' : f.endTime}` < `${f.startDay}${f.allDay ? '' : f.startTime}`) return 'Kết thúc phải sau bắt đầu.'
  if (f.freq !== 'none' && !(f.interval >= 1 && f.interval <= 999 && Number.isInteger(f.interval))) return 'Số kỳ lặp phải từ 1 đến 999.'
  if (f.freq !== 'none' && f.until && f.until < f.startDay) return 'Ngày kết thúc lặp phải sau ngày bắt đầu.'
  return ''
}

export function EntryDialog(props: Props) {
  const { event: o, note, userId, onClose, onChanged } = props
  const dialog = useRef<HTMLDialogElement>(null)
  const [start] = useState(() => initial(props))
  const [form, setForm] = useState(start)
  const [asNote, setAsNote] = useState(props.asNote)
  const [showNote, setShowNote] = useState(!!start.eventNote)
  const [scope, setScope] = useState<'save' | 'delete' | null>(null)
  const [typing, setTyping] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const last = useRef<{ key: string; op: Operation } | null>(null)
  const editing = !!(o || note)
  const set = (patch: Partial<Form>) => { setForm((f) => ({ ...f, ...patch })); setScope(null) }
  useEffect(() => { dialog.current?.showModal() }, [])

  function close() {
    if (busy) return
    if (JSON.stringify(form) !== JSON.stringify(start) && !confirm('Bỏ nội dung đang nhập?')) return
    onClose()
  }

  function moveStart(day: string, time: string) {
    if (!day) return set({ startDay: day })
    const before = parseWall(`${form.startDay || day}T${form.startTime}:00`), next = parseWall(`${day}T${time}:00`)
    const end = parseWall(`${form.endDay || day}T${form.endTime}:00`)
    const moved = new Date(end.getTime() + next.getTime() - before.getTime())
    const old = weekday(before)
    const kept = form.weekdays.length === 1 && form.weekdays[0] === old ? [] : form.weekdays
    set({
      startDay: day, startTime: time, endDay: formatDay(moved), endTime: formatTime(moved),
      weekdays: form.freq === 'weekly' ? [...new Set([...kept, weekday(next)])] : form.weekdays,
    })
  }

  function toggleAllDay(allDay: boolean) {
    // Returning from all-day gives a usable one-hour slot.
    const reset = !allDay && form.startTime === '00:00'
    set({ allDay, startWrong: false, endWrong: false, ...(reset && { startTime: '09:00', endTime: '10:00' }) })
  }

  /** Reuses the operation id when the same content is retried after a failure. */
  async function run(key: string, build: () => Change[]) {
    setBusy(true)
    setError('')
    if (last.current?.key !== key) last.current = { key, op: operation(build()) }
    try {
      await apply(last.current.op)
      if (!asNote) localStorage.setItem(COLOR_KEY, form.color)
      await onChanged()
      onClose()
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Chưa lưu được. Thử lại.')
      void onChanged()
      setBusy(false)
    }
  }

  function save(all?: boolean) {
    if (busy) return
    if (asNote) {
      if (!form.title.trim() && !form.content.trim()) return setError('Nhập tiêu đề hoặc nội dung ghi chú.')
      if (!form.noteDay) return setError('Chọn ngày cho ghi chú.')
      return void run(`note${JSON.stringify(form)}`, () => saveNote(userId, note ?? null,
        { title: form.title, content: form.content, is_pinned: form.pinned, day: form.noteDay }))
    }
    if (!form.title.trim()) return setError('Nhập tiêu đề sự kiện.')
    if (timeProblem(form)) { setTyping(false); return setError('') }
    const values = eventValues(form)
    if (!o) return void run(`event${JSON.stringify(form)}`, () => createEvent(userId, values))
    const series = o.event.repeat_freq !== 'none' && !ruleChanged(o.event, values)
    if (series && all === undefined) return setScope('save')
    if (all !== false && resetsExclusions(o, values)
      && !confirm('Những lần đã xóa hoặc sửa riêng trước đây sẽ được tính lại và có thể hiện lại trên lịch. Tiếp tục?')) return
    void run(`${all}${JSON.stringify(form)}`, () => all === false ? updateOne(o, values) : updateAll(o, values))
  }

  function remove(all?: boolean) {
    if (o && o.event.repeat_freq !== 'none' && all === undefined) return setScope('delete')
    if (all === undefined && !confirm(note ? 'Xóa ghi chú này?' : 'Xóa sự kiện này?')) return
    void run(`delete${all}`, () => note ? deleteNote(note) : all === false ? deleteOne(o!) : deleteEvent(o!.event))
  }

  // A half-typed time is not a mistake yet.
  const problem = asNote || typing ? '' : timeProblem(form)
  const unit = REPEATS.find(([k]) => k === form.freq)![2]
  return (
    <dialog
      ref={dialog} aria-label={editing ? (asNote ? 'Sửa ghi chú' : 'Sửa sự kiện') : 'Tạo mới'}
      onCancel={(e) => { e.preventDefault(); close() }}
      onClose={onClose}
      onKeyDown={(e) => {
        if (e.key === 'Enter' && e.ctrlKey) { e.preventDefault(); save() }
        // Chrome may close on a second Escape without asking, so never leave it to the browser.
        if (e.key === 'Escape') { e.preventDefault(); if (!e.repeat) close() }
      }}
      onMouseDown={(e) => { if (e.target === dialog.current) close() }}
    >
      <form onSubmit={(e) => { e.preventDefault(); save() }} noValidate>
        <div className="bar-top">
          <button type="button" aria-label="Đóng" onClick={close}>✕</button>
          {editing ? <strong>{asNote ? 'Sửa ghi chú' : 'Sửa sự kiện'}</strong> : (
            <div className="switch" role="group" aria-label="Loại">
              <button type="button" aria-pressed={!asNote} onClick={() => { setAsNote(false); setError('') }}>Sự kiện</button>
              <button type="button" aria-pressed={asNote} onClick={() => { setAsNote(true); setError('') }}>Ghi chú</button>
            </div>
          )}
          <button className="primary" disabled={busy}>{busy ? 'Đang lưu…' : 'Lưu'}</button>
        </div>
        {error && <p className="error" role="alert">{error}</p>}
        <input
          className="title" autoFocus maxLength={asNote ? 200 : 500} value={form.title} aria-label="Tiêu đề"
          placeholder={asNote ? 'Tiêu đề ghi chú' : 'Tiêu đề sự kiện'} onChange={(e) => set({ title: e.target.value })}
        />
        {asNote ? <>
          <textarea className="content" aria-label="Nội dung" placeholder="Nội dung…" value={form.content} onChange={(e) => set({ content: e.target.value })} />
          <div className="row">
            <label>Ngày <input type="date" value={form.noteDay} onChange={(e) => set({ noteDay: e.target.value })} /></label>
            <label className="check"><input type="checkbox" checked={form.pinned} onChange={(e) => set({ pinned: e.target.checked })} /> 📌 Ghim</label>
          </div>
        </> : <>
          <label className="row"><span>Cả ngày</span><input type="checkbox" checked={form.allDay} onChange={(e) => toggleAllDay(e.target.checked)} /></label>
          <div className="row"><span>Bắt đầu</span><span>
            <input type="date" aria-label="Ngày bắt đầu" value={form.startDay} onChange={(e) => moveStart(e.target.value, form.startTime)} />
            {!form.allDay && <TimeInput label="Giờ bắt đầu" value={form.startTime} onTyping={setTyping} onChange={(t) => {
              if (t) moveStart(form.startDay, t)
              set({ startWrong: !t })
            }} />}
          </span></div>
          <div className="row"><span>Kết thúc</span><span>
            <input type="date" aria-label="Ngày kết thúc" value={form.endDay} onChange={(e) => set({ endDay: e.target.value })} />
            {!form.allDay && <TimeInput label="Giờ kết thúc" value={form.endTime} onTyping={setTyping} onChange={(t) => set({ endWrong: !t, ...(t && { endTime: t }) })} />}
          </span></div>
          {problem && <p className="error" role="alert">{problem}</p>}
          <div className="row"><span>Màu</span><span className="colors">
            {Object.entries(COLORS).map(([key, c]) => (
              <button key={key} type="button" className={`c-${key}`} aria-label={c.name} title={c.name} aria-pressed={form.color === key} onClick={() => set({ color: key })} />
            ))}
          </span></div>
          <label className="row"><span>Lặp lại</span>
            <select value={form.freq} onChange={(e) => {
              const freq = e.target.value as Frequency
              set({ freq, weekdays: freq === 'weekly' && form.startDay ? [weekday(parseDay(form.startDay))] : [] })
            }}>{REPEATS.map(([key, name]) => <option key={key} value={key}>{name}</option>)}</select>
          </label>
          {form.freq !== 'none' && <div className="repeat">
            <label className="row"><span>Mỗi</span><span>
              <input type="number" min={1} max={999} value={form.interval || ''} onChange={(e) => set({ interval: Number(e.target.value) })} /> {unit}
            </span></label>
            {form.freq === 'weekly' && <div className="row"><span>Vào</span><span className="weekday-picker">
              {WEEKDAYS.map((name, i) => {
                const own = !!form.startDay && weekday(parseDay(form.startDay)) === i + 1, on = form.weekdays.includes(i + 1)
                return <button key={name} type="button" aria-pressed={on} disabled={own && on}
                  onClick={() => set({ weekdays: on ? form.weekdays.filter((w) => w !== i + 1) : [...form.weekdays, i + 1] })}>{name}</button>
              })}
            </span></div>}
            <div className="row"><span>Đến</span><span>
              <input type="date" aria-label="Ngày kết thúc lặp" value={form.until} onChange={(e) => set({ until: e.target.value })} />
              {form.until ? <button type="button" onClick={() => set({ until: '' })}>Không kết thúc</button> : ' Không kết thúc'}
            </span></div>
          </div>}
          {showNote
            ? <textarea aria-label="Ghi chú" placeholder="Ghi chú" value={form.eventNote} onChange={(e) => set({ eventNote: e.target.value })} />
            : <button type="button" className="link" onClick={() => setShowNote(true)}>+ Thêm ghi chú</button>}
        </>}
        {scope ? (
          <div className="scope" role="group" aria-label={scope === 'save' ? 'Lưu thay đổi cho' : 'Xóa'}>
            <strong>{scope === 'save' ? 'Lưu thay đổi cho' : 'Xóa'}</strong>
            <button type="button" autoFocus disabled={busy} onClick={() => scope === 'save' ? save(false) : remove(false)}>Chỉ lần này</button>
            <button type="button" disabled={busy} onClick={() => scope === 'save' ? save(true) : remove(true)}>Tất cả các lần</button>
          </div>
        ) : editing && <button type="button" className="link danger" disabled={busy} onClick={() => remove()}>Xóa {asNote ? 'ghi chú' : 'sự kiện'}</button>}
      </form>
    </dialog>
  )
}
