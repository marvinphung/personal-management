import { createHash, createHmac, timingSafeEqual } from 'node:crypto'

const COOKIE = '__Host-pmv_gate', DAYS = 30
const digest = (value: string) => createHash('sha256').update(value).digest()
export const same = (a: string, b: string) => timingSafeEqual(digest(a), digest(b))
/** Keyed by the password, so changing it on Vercel signs every browser out. */
const sign = (expires: string, password: string) => createHmac('sha256', password).update(`pmv-gate:${expires}`).digest('hex')

export function opened(request: Request) {
  const password = process.env.CALENDAR_PASSWORD
  if (!password) return false
  const value = request.headers.get('cookie')?.split(/;\s*/).find((c) => c.startsWith(`${COOKIE}=`))?.slice(COOKIE.length + 1)
  const [expires = '', signature = ''] = value?.split('.') ?? []
  return /^\d+$/.test(expires) && Number(expires) > Date.now() && same(signature, sign(expires, password))
}

const cookie = (value: string, age: number) => `${COOKIE}=${value}; Path=/; Max-Age=${age}; HttpOnly; Secure; SameSite=Lax`
export function openCookie(password: string) {
  const expires = String(Date.now() + DAYS * 864e5)
  return cookie(`${expires}.${sign(expires, password)}`, DAYS * 86400)
}
export const lockCookie = cookie('', 0)
