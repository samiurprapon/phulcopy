// Copies dist/index.html → dist/404.html so static hosts that serve 404.html
// for unknown paths (e.g. GitHub Pages) fall back to the SPA for client-side
// routes like /changelog on refresh / deep-link.
import { copyFileSync, existsSync } from "node:fs"

const src = "dist/index.html"
const dest = "dist/404.html"

if (!existsSync(src)) {
  console.error(`✗ ${src} not found — run vite build first`)
  process.exit(1)
}
copyFileSync(src, dest)
console.log(`✓ SPA fallback written: ${dest}`)
