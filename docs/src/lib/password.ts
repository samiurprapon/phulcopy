// Crypto-secure password generation utilities — mirrors the native app's approach
// (system CSPRNG + rejection sampling to eliminate modulo bias).

export const CHARSETS = {
  lower: "abcdefghijklmnopqrstuvwxyz",
  upper: "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
  digits: "0123456789",
  symbols: "!@#$%^&*()-_=+[]{};:,.?/",
} as const

const AMBIGUOUS = /[Il1O0o]/g

export type GenOptions = {
  length: number
  lower: boolean
  upper: boolean
  digits: boolean
  symbols: boolean
  excludeAmbiguous: boolean
}

export function buildAlphabet(opts: GenOptions): string {
  let a = ""
  if (opts.lower) a += CHARSETS.lower
  if (opts.upper) a += CHARSETS.upper
  if (opts.digits) a += CHARSETS.digits
  if (opts.symbols) a += CHARSETS.symbols
  if (opts.excludeAmbiguous) a = a.replace(AMBIGUOUS, "")
  return a
}

export function alphabetSize(opts: GenOptions): number {
  return new Set(buildAlphabet(opts)).size
}

export function generatePassword(opts: GenOptions): string {
  const chars = [...new Set(buildAlphabet(opts))]
  if (chars.length === 0) return ""
  const n = opts.length
  const max = Math.floor(256 / chars.length) * chars.length
  const out: string[] = []
  const buf = new Uint8Array(n * 8)

  const fill = () => {
    crypto.getRandomValues(buf)
    for (let i = 0; i < buf.length && out.length < n; i++) {
      const b = buf[i]
      if (b < max) out.push(chars[b % chars.length])
    }
  }

  fill()
  let guard = 0
  while (out.length < n && guard++ < 8) fill()
  while (out.length < n) out.push(chars[0])

  return out.join("")
}

export function entropyBits(alphabetLen: number, length: number): number {
  if (alphabetLen <= 1) return 0
  return Math.round(length * Math.log2(alphabetLen))
}

export type Strength = "weak" | "fair" | "strong"

export function strengthFromBits(bits: number): Strength {
  if (bits < 40) return "weak"
  if (bits < 60) return "fair"
  return "strong"
}

export function maskPassword(pw: string): string {
  if (pw.length <= 6) return "•".repeat(pw.length)
  return `${pw.slice(0, 3)}${"•".repeat(Math.min(pw.length - 6, 10))}${pw.slice(-3)}`
}
