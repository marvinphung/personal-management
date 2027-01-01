import { useState } from 'react'
import { parseTime } from '../lib/recurrence'

interface Props {
  label: string
  value: string
  /** Receives null while the text is not a time. */
  onChange: (value: string | null) => void
  onTyping: (typing: boolean) => void
}

/** A typed 24-hour time. The browser's own field follows the system locale and may show AM/PM. */
export function TimeInput({ label, value, onChange, onTyping }: Props) {
  // Null shows the saved value; text is kept while typing and when it is wrong.
  const [text, setText] = useState<string | null>(null)
  return <input
    className="time" type="text" inputMode="numeric" autoComplete="off" maxLength={5} placeholder="19:30"
    aria-label={label} aria-invalid={text !== null && parseTime(text) === null} value={text ?? value}
    onFocus={(e) => { setText(text ?? value); onTyping(true); e.target.select() }}
    onChange={(e) => { setText(e.target.value); onChange(parseTime(e.target.value)) }}
    onBlur={() => { if (text !== null && parseTime(text)) setText(null); onTyping(false) }}
  />
}
