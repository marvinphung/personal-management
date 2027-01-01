import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { handle } from './app'

const middleware = (r: Request) => handle(r, () => new Response('file'))
const get = (cookie?: string, path = '/') => middleware(new Request(`https://cal.test${path}`, { headers: cookie ? { cookie } : {} }))
const post = (password: string) => middleware(new Request('https://cal.test/', { method: 'POST', body: new URLSearchParams({ password }) }))
const passes = (r: Response) => r.status === 200
beforeEach(() => vi.stubEnv('CALENDAR_PASSWORD', 'Gia@2026'))
afterEach(() => { vi.unstubAllEnvs(); vi.useRealTimers() })

test('without the password nothing is served, scripts included', async () => {
  for (const path of ['/', '/assets/index.js', '/favicon.svg']) {
    const r = await get(undefined, path)
    expect([r.status, passes(r)]).toEqual([401, false])
  }
})
test('a wrong password sets no cookie', async () => {
  for (const wrong of ['gia@2026', '']) {
    const r = await post(wrong)
    expect([r.status, r.headers.get('set-cookie')]).toEqual([401, null])
    expect(await r.text()).toContain('Mật khẩu chưa đúng.')
  }
})
test('the right password opens the site until it expires or changes', async () => {
  const r = await post('Gia@2026')
  expect([r.status, r.headers.get('location')]).toEqual([303, '/'])
  const set = r.headers.get('set-cookie')!, cookie = set.split(';')[0]!
  expect(set).toMatch(/HttpOnly; Secure/)
  expect(set).not.toContain('Gia@2026')
  expect(passes(await get(`a=1; ${cookie}`))).toBe(true)
  vi.stubEnv('CALENDAR_PASSWORD', 'khac')
  expect(passes(await get(cookie))).toBe(false)
  vi.stubEnv('CALENDAR_PASSWORD', 'Gia@2026')
  vi.useFakeTimers({ now: Date.now() + 31 * 864e5, toFake: ['Date'] })
  expect(passes(await get(cookie))).toBe(false)
})
test('a forged cookie is refused', async () => {
  for (const c of ['x', '9999999999999.', `9999999999999.${'0'.repeat(64)}`]) expect(passes(await get(`__Host-pmv_gate=${c}`))).toBe(false)
})
test('a missing setting keeps the site closed', async () => {
  vi.stubEnv('CALENDAR_PASSWORD', '')
  expect((await get()).status).toBe(503)
  expect((await post('')).status).toBe(503)
})
test('locking clears the cookie', async () => {
  const cookie = (await post('Gia@2026')).headers.get('set-cookie')!.split(';')[0]!
  const r = await middleware(new Request('https://cal.test/lock', { method: 'POST', headers: { cookie } }))
  expect([r.status, r.headers.get('location')]).toEqual([303, '/'])
  expect(r.headers.get('set-cookie')).toMatch(/^__Host-pmv_gate=; .*Max-Age=0/)
})
