// Regenerates all web assets from a SINGLE source: ../phulcopy.png (transparent cauliflower).
// Everything (in-page logo, favicons, og-image) derives from this one file.
// Run: node scripts/gen-assets.mjs  (from the docs/ directory)
import sharp from "sharp"

const SRC = "../phulcopy.png" // repo-root transparent cauliflower (666x666 RGBA)
const OUT = "public"
const A = "public/assets"

async function run() {
  // Canonical in-page source + webp derivative (single cached file for all <img> usages)
  await sharp(SRC).png().toFile(`${A}/phulcopy.png`)
  await sharp(SRC).webp({ quality: 92 }).toFile(`${A}/phulcopy.webp`)

  // Favicons + apple-touch-icon — transparent (raw), resized from source. No .flatten() → alpha preserved.
  await sharp(SRC).resize(180, 180).png().toFile(`${OUT}/apple-touch-icon.png`)
  await sharp(SRC).resize(32, 32).png().toFile(`${OUT}/favicon-32.png`)
  await sharp(SRC).resize(16, 16).png().toFile(`${OUT}/favicon-16.png`)
  await sharp(SRC).resize(192, 192).png().toFile(`${OUT}/icon-192.png`)

  // og-image (1200x630) — emerald gradient + wordmark + transparent cauliflower
  const cauliLayer = await sharp(SRC).resize(440, 440).png().toBuffer()
  const svg = Buffer.from(`<svg width="1200" height="630" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="g" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#ecfdf5"/>
      <stop offset="1" stop-color="#bbf7d0"/>
    </linearGradient>
  </defs>
  <rect width="1200" height="630" fill="url(#g)"/>
  <text x="84" y="280" font-family="Inter, Arial, sans-serif" font-size="96" font-weight="700" fill="#064e3b">Phulcopy</text>
  <text x="88" y="348" font-family="Inter, Arial, sans-serif" font-size="42" font-weight="500" fill="#047857">Healthy clipboard for macOS</text>
  <text x="88" y="520" font-family="Inter, Arial, sans-serif" font-size="28" fill="#065f46" opacity="0.65">macOS 14.0+  ·  Local-first  ·  No cloud, no tracking</text>
</svg>`)
  await sharp(svg)
    .composite([{ input: cauliLayer, left: 720, top: 150 }])
    .png()
    .toFile(`${OUT}/og-image.png`)

  console.log("✓ assets generated from ../phulcopy.png")
}

run().catch((e) => {
  console.error(e)
  process.exit(1)
})
