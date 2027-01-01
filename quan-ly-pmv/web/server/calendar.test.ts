import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { openCookie } from './gate'

const ENV = { CALENDAR_PASSWORD: 'Gia@2026', SUPABASE_URL: 'https://x.supabase.co', SUPABASE_ANON_KEY: 'sb_publishable_x', PMV_EMAIL: 'a@example.com', PMV_PASSWORD: 'tai-khoan' }
let calls: { path: string; body: string }[] = [], rpc: () => Response
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })
beforeEach(() => {
  vi.resetModules()
  vi.spyOn(console, 'error').mockImplementation(() => {})
  for (const [k, v] of Object.entries(ENV)) vi.stubEnv(k, v)
  calls = []
  rpc = () => json({ conflict: false })
  vi.stubGlobal('fetch', async (input: string | URL | Request, init?: RequestInit) => {
    const path = new URL(input instanceof Request ? input.url : input).pathname
    calls.push({ path, body: String(init?.body ?? '') })
    if (path.startsWith('/auth/')) return json({ access_token: 'bi-mat', refresh_token: 'r', token_type: 'bearer', expires_in: 3600, user: { id: 'u1' } })
    if (path.endsWith('/rpc/finance_apply')) return rpc()
    return json(path.endsWith('/notes') ? [{ id: 'n' }] : [{ id: 'e' }])
  })
})
afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); vi.restoreAllMocks() })

const request = (body?: unknown, open = true) => new Request('https://cal.test/api/calendar', {
  method: body ? 'POST' : 'GET', body: body ? JSON.stringify(body) : undefined,
  headers: open ? { cookie: openCookie('Gia@2026').split(';')[0]! } : {},
})
const load = async () => {
  const { handle } = await import('./app')
  const run = (r: Request) => handle(r, () => undefined)
  return { GET: run, POST: run }
}
const change = (table: string) => ({ id: 'op', changes: [{ table, data: {} }] })

test('data needs the password', async () => {
  const api = await load()
  expect((await api.GET(request(undefined, false))).status).toBe(401)
  expect((await api.POST(request(change('notes'), false))).status).toBe(401)
  expect(calls).toEqual([])
})
test('reads only the calendar, signs in once and never returns the session', async () => {
  const api = await load()
  const text = await (await api.GET(request())).text()
  expect(JSON.parse(text)).toEqual({ user_id: 'u1', events: [{ id: 'e' }], notes: [{ id: 'n' }] })
  await api.GET(request())
  expect(calls.filter((c) => c.path.startsWith('/auth/'))).toHaveLength(1)
  expect(new Set(calls.slice(1).map((c) => c.path))).toEqual(new Set(['/rest/v1/calendar_events', '/rest/v1/notes']))
  expect(text).not.toContain('bi-mat')
})
test('finance tables are refused, mixed in or not', async () => {
  const api = await load()
  for (const table of ['transactions', 'debts', 'accounts', '']) {
    const mixed = { id: 'op', changes: [...change('notes').changes, ...change(table).changes] }
    expect((await api.POST(request(change(table)))).status).toBe(400)
    expect((await api.POST(request(mixed))).status).toBe(400)
  }
  for (const bad of [{}, { id: 'op', changes: [] }, { id: 'op', changes: [null] }]) expect((await api.POST(request(bad))).status).toBe(400)
  expect(calls).toEqual([])
})
test('reports saved, conflict, clock and failure separately', async () => {
  const api = await load()
  const save = async () => (await api.POST(request(change('calendar_events')))).status
  expect(await save()).toBe(204)
  rpc = () => json({ conflict: true })
  expect(await save()).toBe(409)
  rpc = () => json({ message: 'Device clock is ahead', code: 'P0001' }, 400)
  expect(await save()).toBe(425)
  rpc = () => json({ message: 'x', code: 'P0001' }, 400)
  expect(await save()).toBe(502)
})
test('missing account settings fail without a request', async () => {
  vi.stubEnv('PMV_PASSWORD', '')
  const api = await load()
  expect((await api.GET(request())).status).toBe(503)
  expect(calls).toEqual([])
})
test('a refused account is reported apart from network trouble', async () => {
  const api = await load(), before = globalThis.fetch
  vi.stubGlobal('fetch', async () => json({ code: 'invalid_credentials', message: 'x' }, 400))
  expect((await api.GET(request())).status).toBe(503)
  vi.stubGlobal('fetch', async () => { throw new TypeError('offline') })
  expect((await api.GET(request())).status).toBe(502)
  vi.stubGlobal('fetch', before)
  expect((await api.GET(request())).status).toBe(200)
})
