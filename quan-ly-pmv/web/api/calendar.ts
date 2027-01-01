import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { opened } from '../server/gate.js'

// The PMV account stays here. The browser only ever gets these two tables,
// so the page password does not open any finance data.
const TABLES = ['calendar_events', 'notes']
const PAGE = 500

interface Login { client: SupabaseClient; userId: string; expires: number }
let login: Promise<Login> | undefined

async function signIn(): Promise<Login> {
  const { SUPABASE_URL, SUPABASE_ANON_KEY, PMV_EMAIL, PMV_PASSWORD } = process.env
  if (!SUPABASE_URL || !SUPABASE_ANON_KEY || !PMV_EMAIL || !PMV_PASSWORD) throw new Error('Missing environment variables')
  const client = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { auth: { persistSession: false, autoRefreshToken: false } })
  const { data, error } = await client.auth.signInWithPassword({ email: PMV_EMAIL, password: PMV_PASSWORD })
  if (error) throw error
  return { client, userId: data.user.id, expires: data.session.expires_at! * 1000 }
}
async function account() {
  const current = await login?.catch(() => undefined)
  if (!current || current.expires < Date.now() + 60_000) login = signIn()
  return login!
}

async function all(client: SupabaseClient, table: string) {
  const rows: unknown[] = []
  for (;;) {
    let query = client.from(table).select('*').is('deleted_at', null)
    if (table === 'notes') query = query.not('reminder_at', 'is', null)
    const { data, error } = await query.order('id').range(rows.length, rows.length + PAGE - 1)
    if (error) throw error
    rows.push(...data)
    if (data.length < PAGE) return rows
  }
}

const reply = (status: number, body?: unknown) =>
  new Response(body === undefined ? null : JSON.stringify(body), {
    status, headers: { 'content-type': 'application/json', 'cache-control': 'no-store' },
  })
/** Logs the kind of failure only: messages can hold calendar text or credentials. */
function failed(error: unknown) {
  login = undefined
  const { name, code, status } = error as { name?: string; code?: string; status?: number }
  console.error('calendar', name, code, status, error instanceof Error && error.message === 'Missing environment variables' ? error.message : '')
  return reply(502)
}

export async function GET(request: Request) {
  if (!opened(request)) return reply(401)
  try {
    const { client, userId } = await account()
    const [events, notes] = await Promise.all(TABLES.map((t) => all(client, t)))
    return reply(200, { user_id: userId, events, notes })
  } catch (error) { return failed(error) }
}

export async function POST(request: Request) {
  if (!opened(request)) return reply(401)
  const body = await request.json().catch(() => null) as { id?: unknown; changes?: unknown } | null
  const changes = body?.changes
  if (typeof body?.id !== 'string' || !Array.isArray(changes) || !changes.length
    || !changes.every((c) => TABLES.includes(c?.table))) return reply(400)
  try {
    const { client } = await account()
    const { data, error } = await client.rpc('finance_apply', { operation_id: body.id, changes })
    if (error?.message.includes('clock is ahead')) return reply(425)
    if (error) throw error
    return reply(data?.conflict ? 409 : 204)
  } catch (error) { return failed(error) }
}
