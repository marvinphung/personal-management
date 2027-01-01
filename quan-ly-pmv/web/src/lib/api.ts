import type { CalendarEvent, Change, Note } from './entries'

export class Locked extends Error {
  constructor() { super('Web đã khóa lại.') }
}

const OFFLINE = 'Không tải được lịch mới nhất. Kiểm tra mạng.'
export async function load(): Promise<{ user_id: string; events: CalendarEvent[]; notes: Note[] }> {
  const response = await fetch('/api/calendar').catch(() => { throw new Error(OFFLINE) })
  if (response.status === 401) throw new Locked()
  if (response.status === 503) throw new Error('Máy chủ chưa có tài khoản PMV hoặc tài khoản bị từ chối, nên chưa xem và sửa được lịch.')
  if (!response.ok) throw new Error(OFFLINE)
  return response.json()
}

export interface Operation { id: string; changes: Change[] }
export function operation(changes: Change[]): Operation {
  const id = crypto.randomUUID(), now = new Date().toISOString()
  return { id, changes: changes.map((c) => ({ ...c, data: { ...c.data, client_modified_at: now, mutation_id: id } }) as Change) }
}
const MESSAGES: Record<number, string> = {
  401: 'Web đã khóa lại. Chép nội dung ra chỗ khác, tải lại trang rồi nhập mật khẩu.',
  409: 'Mục này vừa được sửa ở nơi khác. Lịch đã tải bản mới, hãy đóng rồi mở lại để xem.',
  425: 'Đồng hồ máy tính đang chạy nhanh. Chỉnh lại giờ rồi lưu lại.',
}
/** Retrying the same operation is safe: the server stores its result by id. */
export async function apply(op: Operation) {
  const status = await fetch('/api/calendar', {
    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(op),
  }).then((r) => r.status, () => 0)
  if (status !== 204) throw new Error(MESSAGES[status] ?? 'Chưa lưu được. Nội dung vẫn còn ở đây, kiểm tra mạng rồi thử lại.')
}
