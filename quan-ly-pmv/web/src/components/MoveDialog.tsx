import { useEffect, useRef } from 'react'

interface Props { title: string; day: string; canAll: boolean; onPick: (all: boolean) => void; onClose: () => void }

/** Asks which occurrences of a repeated event to move. */
export function MoveDialog({ title, day, canAll, onPick, onClose }: Props) {
  const dialog = useRef<HTMLDialogElement>(null)
  useEffect(() => { dialog.current?.showModal() }, [])
  return (
    <dialog ref={dialog} aria-label="Chuyển sự kiện lặp" onClose={onClose} onMouseDown={(e) => { if (e.target === dialog.current) onClose() }}>
      <form onSubmit={(e) => e.preventDefault()}>
        <strong>Chuyển “{title}” sang {day}</strong>
        {!canAll && <p>Cả chuỗi lặp không dời sang ngày này được.</p>}
        <div className="row">
          <button type="button" onClick={onClose}>Hủy</button>
          <span>
            <button type="button" autoFocus onClick={() => onPick(false)}>Chỉ lần này</button>
            {canAll && <button type="button" onClick={() => onPick(true)}>Tất cả các lần</button>}
          </span>
        </div>
      </form>
    </dialog>
  )
}
