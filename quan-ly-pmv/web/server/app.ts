import { GET, POST } from './calendar.ts'
import { lockCookie, openCookie, opened, same } from './gate.ts'

function page(status: number, error = '') {
  return new Response(`<!doctype html>
<html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow"><title>Lịch PMV</title><style>
:root { color-scheme: light dark; font: 15px/1.45 system-ui, sans-serif; color: light-dark(#071f31, #ecf5f4); background: light-dark(#f4faf9, #071217) }
* { box-sizing: border-box } body { margin: 0 } h1, p { margin: 0 }
form { display: grid; gap: 16px; width: min(360px, 100% - 32px); margin: 16vh auto }
label { display: grid; gap: 4px }
input, button { font: inherit; border-radius: 8px; padding: 7px 10px }
input { color: inherit; border: 1px solid light-dark(#d6ebea, #244248); background: light-dark(#fff, #0d1e21) }
button { border: 0; cursor: pointer; font-weight: 600; color: light-dark(#fff, #071217); background: light-dark(#005e5d, #4dd9c8) }
p { color: light-dark(#bf360c, #ff8a80) }
</style></head><body><form method="post" action="/"><h1>Lịch PMV</h1>
<label>Mật khẩu<input name="password" type="password" autocomplete="current-password" required autofocus></label>
${error && `<p role="alert">${error}</p>`}<button>Mở lịch</button></form></body></html>`, {
    status,
    headers: {
      'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store',
      'content-security-policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'",
    },
  })
}

const home = (cookie: string) => new Response(null, {
  status: 303, headers: { location: '/', 'cache-control': 'no-store', 'set-cookie': cookie },
})

// One attempt at a time, each taking a second, whether right or wrong.
let attempts = Promise.resolve()
const wait = () => attempts = attempts.then(() => new Promise((done) => setTimeout(done, 1000)))

/** Answers everything; files and data are only reachable once the password is accepted. */
export async function handle(request: Request, file: (path: string) => Response | undefined) {
  const password = process.env.CALENDAR_PASSWORD
  if (!password) return page(503, 'Máy chủ chưa cài CALENDAR_PASSWORD.')
  const { pathname } = new URL(request.url), post = request.method === 'POST'
  if (!opened(request)) {
    if (!post || pathname !== '/') return page(401)
    const given = await request.formData().then((f) => f.get('password'), () => null)
    await wait()
    return typeof given === 'string' && same(given, password) ? home(openCookie(password)) : page(401, 'Mật khẩu chưa đúng.')
  }
  if (post && pathname === '/lock') return home(lockCookie)
  if (pathname === '/api/calendar') return post ? POST(request) : GET()
  return file(pathname === '/' ? '/index.html' : pathname) ?? new Response('Not found', { status: 404 })
}
