import { useEffect, useRef, useState, type PointerEvent as Press } from 'react'
import type { EventOccurrence, Note } from '../lib/entries'

/** An event or a note picked up from a day (yyyy-MM-dd). */
export type Dragged = { day: string } & ({ event: EventOccurrence; note?: undefined } | { note: Note; event?: undefined })
interface State { item: Dragged; x: number; y: number; over: string | null; turn: number }

const at = (x: number, y: number, name: string) =>
  document.elementFromPoint(x, y)?.closest(`[data-${name}]`)?.getAttribute(`data-${name}`) ?? null

/**
 * Drags with pointer events: browsers disagree on native dragging from buttons.
 * Elements with data-day take a drop; holding over data-turn changes the month.
 */
export function useDayDrag(onDrop: (item: Dragged, day: string) => void, onTurn: (offset: number) => void) {
  const [drag, setDrag] = useState<State | null>(null)
  const latest = useRef({ onDrop, onTurn })
  latest.current = { onDrop, onTurn }
  const stop = useRef<(() => void) | null>(null)
  useEffect(() => () => stop.current?.(), [])

  const turn = drag?.turn ?? 0
  useEffect(() => {
    if (!turn) return
    const timer = setInterval(() => latest.current.onTurn(turn), 700)
    return () => clearInterval(timer)
  }, [turn])

  function start(e: Press, item: Dragged | undefined) {
    if (!item || e.button !== 0 || e.pointerType === 'touch') return
    stop.current?.()
    const { clientX, clientY, pointerId } = e
    let moving = false
    const move = (p: PointerEvent) => {
      if (p.pointerId !== pointerId) return
      if (!moving && Math.hypot(p.clientX - clientX, p.clientY - clientY) < 6) return
      moving = true
      const { clientX: x, clientY: y } = p
      setDrag({ item, x, y, over: at(x, y, 'day'), turn: Number(at(x, y, 'turn')) })
    }
    const up = (p: PointerEvent) => {
      if (p.pointerId !== pointerId) return
      const day = moving ? at(p.clientX, p.clientY, 'day') : null
      end(true)
      if (day) latest.current.onDrop(item, day)
    }
    const key = (k: KeyboardEvent) => {
      if (!moving) return
      k.preventDefault()
      k.stopPropagation()
      if (k.key === 'Escape') end()
    }
    // Releasing over the starting element also clicks it, which would open the form.
    const click = (c: MouseEvent) => { c.preventDefault(); c.stopPropagation() }
    const cancel = () => end()
    const end = (released = false) => {
      stop.current = null
      window.removeEventListener('pointermove', move)
      window.removeEventListener('pointerup', up)
      window.removeEventListener('pointercancel', cancel)
      window.removeEventListener('blur', cancel)
      window.removeEventListener('keydown', key, true)
      if (moving) {
        window.addEventListener('click', click, true)
        // That click comes right after the release, or never if the element is gone.
        const release = () => setTimeout(() => window.removeEventListener('click', click, true))
        if (released) release()
        else window.addEventListener('pointerup', release, { once: true })
      }
      setDrag(null)
    }
    stop.current = cancel
    window.addEventListener('pointermove', move)
    window.addEventListener('pointerup', up)
    window.addEventListener('pointercancel', cancel)
    window.addEventListener('blur', cancel)
    window.addEventListener('keydown', key, true)
  }
  return { drag, start }
}
