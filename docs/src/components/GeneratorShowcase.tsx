import { useState } from "react"
import { Check, Copy, Eye, EyeOff, RefreshCw, ShieldCheck } from "lucide-react"
import { useTranslation } from "react-i18next"
import { toast } from "sonner"

import { Button } from "@/components/ui/button"
import {
  alphabetSize,
  entropyBits,
  generatePassword,
  maskPassword,
  strengthFromBits,
  type GenOptions,
  type Strength,
} from "@/lib/password"
import { cn } from "@/lib/utils"

const BULLETS = ["secure", "entropy", "control", "autoregen"] as const

const STRENGTH_COLOR: Record<Strength, string> = {
  weak: "bg-red-500",
  fair: "bg-amber-500",
  strong: "bg-emerald-500",
}
const STRENGTH_TEXT: Record<Strength, string> = {
  weak: "text-red-500",
  fair: "text-amber-500",
  strong: "text-emerald-500",
}

export function GeneratorShowcase() {
  const { t } = useTranslation()

  return (
    <section
      id="generator"
      className="scroll-mt-20 border-y bg-muted/30 py-16 sm:py-20"
    >
      <div className="mx-auto grid max-w-6xl grid-cols-1 items-center gap-10 px-4 sm:px-6 lg:grid-cols-2">
        <div>
          <p className="text-sm font-semibold tracking-wider text-brand uppercase">
            {t("generator.eyebrow")}
          </p>
          <h2 className="mt-2 text-3xl font-bold tracking-tight sm:text-4xl">
            {t("generator.title")}
          </h2>
          <p className="mt-3 max-w-xl text-muted-foreground">
            {t("generator.subtitle")}
          </p>
          <ul className="mt-6 space-y-3">
            {BULLETS.map((b) => (
              <li key={b} className="flex items-start gap-3">
                <span className="mt-0.5 grid size-5 shrink-0 place-items-center rounded-full bg-brand/15 text-brand">
                  <Check className="size-3.5" />
                </span>
                <span className="text-sm text-foreground/90">
                  {t(`generator.bullets.${b}`)}
                </span>
              </li>
            ))}
          </ul>
        </div>

        <GeneratorDemo />
      </div>
    </section>
  )
}

function GeneratorDemo() {
  const { t } = useTranslation()
  const [length, setLength] = useState(20)
  const opts: GenOptions = {
    length,
    lower: true,
    upper: true,
    digits: true,
    symbols: true,
    excludeAmbiguous: false,
  }
  const [pw, setPw] = useState(() => generatePassword(opts))
  const [prevLength, setPrevLength] = useState(length)
  const [reveal, setReveal] = useState(false)
  const bits = entropyBits(alphabetSize(opts), length)
  const strength = strengthFromBits(bits)

  if (prevLength !== length) {
    setPrevLength(length)
    setPw(generatePassword(opts))
  }

  async function copy() {
    try {
      await navigator.clipboard.writeText(pw)
    } catch {
      /* noop */
    }
    toast(t("mockup.copied"))
  }

  return (
    <div className="rounded-2xl border bg-card p-5 shadow-xl shadow-emerald-950/5">
      <div className="flex items-center justify-between gap-2">
        <code className="min-w-0 flex-1 truncate font-mono text-lg tracking-tight">
          {reveal ? pw || "—" : maskPassword(pw)}
        </code>
        <div className="flex shrink-0 items-center gap-1">
          <Button
            variant="ghost"
            size="icon-sm"
            aria-label={
              reveal ? t("mockup.hidePassword") : t("mockup.showPassword")
            }
            onClick={() => setReveal((r) => !r)}
          >
            {reveal ? (
              <EyeOff className="size-4" />
            ) : (
              <Eye className="size-4" />
            )}
          </Button>
          <Button
            variant="ghost"
            size="icon-sm"
            aria-label={t("mockup.regenerate")}
            onClick={() => setPw(generatePassword(opts))}
          >
            <RefreshCw className="size-4" />
          </Button>
          <Button
            variant="secondary"
            size="sm"
            className="gap-1"
            onClick={copy}
          >
            <Copy className="size-3.5" />
            {t("mockup.copyPassword")}
          </Button>
        </div>
      </div>

      <div className="mt-4">
        <div className="mb-1.5 flex items-center justify-between text-xs">
          <span className="inline-flex items-center gap-1.5 text-muted-foreground">
            <ShieldCheck className="size-3.5" />
            {t("mockup.entropy")}
          </span>
          <span className={cn("font-medium", STRENGTH_TEXT[strength])}>
            {t(`mockup.strength.${strength}`)} · {t("mockup.bits", { n: bits })}
          </span>
        </div>
        <div className="h-2 w-full overflow-hidden rounded-full bg-muted">
          <div
            className={cn(
              "h-full rounded-full transition-[width] duration-500",
              STRENGTH_COLOR[strength]
            )}
            style={{ width: `${Math.min(100, bits)}%` }}
          />
        </div>
      </div>

      <div className="mt-4 flex items-center gap-3 text-xs">
        <label htmlFor="gen-len" className="text-muted-foreground">
          {t("mockup.length")}
        </label>
        <input
          id="gen-len"
          type="range"
          min={8}
          max={64}
          value={length}
          onChange={(e) => setLength(Number(e.target.value))}
          className="h-1.5 flex-1 cursor-pointer accent-emerald-500"
        />
        <span className="w-6 text-right font-mono">{length}</span>
      </div>
    </div>
  )
}
