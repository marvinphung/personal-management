import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

const policy = "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'self'"

export default defineConfig(({ command, isSsrBuild }) => ({
  // The server bundle carries its dependencies, so the image needs no install.
  ssr: { noExternal: true as const },
  publicDir: isSsrBuild ? false as const : 'public',
  plugins: [react(), command === 'build' && {
    name: 'content-security-policy',
    transformIndexHtml: () => [{
      tag: 'meta',
      attrs: { 'http-equiv': 'Content-Security-Policy', content: policy },
      injectTo: 'head-prepend' as const,
    }],
  }],
}))
