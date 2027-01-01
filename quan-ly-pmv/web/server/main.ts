import { readdirSync, readFileSync } from 'node:fs'
import { createServer } from 'node:http'
import { extname, join } from 'node:path'
import { handle } from './app.ts'

const TYPES: Record<string, string> = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml' }
const MAX_BODY = 1_000_000
// Only files found at start can be served, so a request path never touches the disk.
const root = join(import.meta.dirname, '../dist')
const files = new Map(readdirSync(root, { recursive: true, withFileTypes: true }).filter((f) => f.isFile()).map((f) => {
  const path = join(f.parentPath, f.name)
  return [path.slice(root.length), { body: readFileSync(path), type: TYPES[extname(path)] ?? 'application/octet-stream' }]
}))
const file = (path: string) => {
  const found = files.get(path)
  return found && new Response(found.body, { headers: {
    'content-type': found.type,
    'cache-control': path.startsWith('/assets/') ? 'private, max-age=31536000, immutable' : 'no-cache',
  } })
}

createServer(async (req, res) => {
  try {
    const chunks: Buffer[] = []
    let size = 0
    for await (const chunk of req) {
      if ((size += chunk.length) > MAX_BODY) { res.writeHead(413, { connection: 'close' }).end(); return }
      chunks.push(chunk)
    }
    const post = req.method === 'POST', headers = new Headers()
    for (const name of ['cookie', 'content-type'] as const) if (req.headers[name]) headers.set(name, req.headers[name])
    const response = await handle(new Request(new URL(req.url ?? '/', 'http://calendar'), {
      method: post ? 'POST' : 'GET', headers, body: post ? Buffer.concat(chunks) : undefined,
    }), file)
    res.writeHead(response.status, {
      'content-security-policy': "frame-ancestors 'none'", 'x-content-type-options': 'nosniff',
      'referrer-policy': 'no-referrer', 'x-robots-tag': 'noindex, nofollow',
      ...Object.fromEntries(response.headers),
    })
    res.end(Buffer.from(await response.arrayBuffer()))
  } catch (error) {
    console.error('request failed', (error as Error).name)
    if (!res.headersSent) res.writeHead(500)
    res.end()
  }
}).listen(Number(process.env.PORT ?? 4190), process.env.HOST ?? '127.0.0.1')
for (const signal of ['SIGINT', 'SIGTERM'] as const) process.on(signal, () => process.exit(0))
