import { type ReactNode, useEffect, useMemo, useState } from "react"
import { AnimatePresence, motion, useReducedMotion } from "framer-motion"
import {
  Ban,
  ClipboardList,
  Copy,
  Eye,
  EyeOff,
  LogOut,
  RefreshCw,
  Search,
  Settings,
  Slash,
  Star,
  Trash2,
} from "lucide-react"
import { useTranslation } from "react-i18next"
import { toast } from "sonner"

import { PopoverSettings } from "@/components/PopoverSettings"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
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

type Item = { id: string; text: string; favorite: boolean; time: string }

const SEED: Item[] = [
  {
    id: "1",
    text: "https://prapon.dev/Phulcopy/",
    favorite: true,
    time: "2m ago",
  },
  { id: "2", text: "Samiur Prapon", favorite: false, time: "8m ago" },
  {
    id: "3",
    text: "let bits = length * Math.log2(alphabet)",
    favorite: false,
    time: "24m ago",
  },
  {
    id: "4",
    text: "Order #4821 — Cauliflower Salad",
    favorite: false,
    time: "1h ago",
  },
  {
    id: "5",
    text: "Ship v0.4.9, lower deploy target, add auto-update",
    favorite: true,
    time: "3h ago",
  },
  {
    id: "6",
    text: "The quick brown fox jumps over the lazy dog",
    favorite: false,
    time: "Yesterday",
  },
  { id: "7", text: "healthy@clipboard.app", favorite: false, time: "2d ago" },
]

const REGEN_MS = 30000

const STRENGTH_STYLE: Record<
  Strength,
  { bar: string; text: string; label: "weak" | "fair" | "strong" }
> = {
  weak: { bar: "bg-red-500", text: "text-red-500", label: "weak" },
  fair: { bar: "bg-amber-500", text: "text-amber-500", label: "fair" },
  strong: { bar: "bg-emerald-500", text: "text-emerald-500", label: "strong" },
}

export function PopoverMockup() {
  const { t } = useTranslation()
  const reduce = useReducedMotion()

  const [tab, setTab] = useState<"clipboard" | "favorites" | "generator">(
    "clipboard"
  )
  const [items, setItems] = useState<Item[]>(SEED)
  const [activeId, setActiveId] = useState<string>(SEED[0].id)
  const [query, setQuery] = useState("")
  const [priv, setPriv] = useState(false)
  const [showSettings, setShowSettings] = useState(false)

  const [opts, setOpts] = useState<GenOptions>({
    length: 16,
    lower: true,
    upper: true,
    digits: true,
    symbols: true,
    excludeAmbiguous: true,
  })
  const [pw, setPw] = useState(() => generatePassword(opts))
  const [prevOpts, setPrevOpts] = useState(opts)
  const [reveal, setReveal] = useState(true)
  const [regen, setRegen] = useState(1)
  const [regenDeps, setRegenDeps] = useState({ tab, reduce, opts })

  const alphaLen = useMemo(() => alphabetSize(opts), [opts])
  const bits = entropyBits(alphaLen, opts.length)
  const strength = strengthFromBits(bits)
  const stStyle = STRENGTH_STYLE[strength]

  // Regenerate the password whenever the options change (render-phase adjustment
  // avoids calling setState inside an effect).
  if (prevOpts !== opts) {
    setPrevOpts(opts)
    setPw(generatePassword(opts))
  }

  // Reset the auto-regen progress when the driving inputs change.
  if (
    regenDeps.tab !== tab ||
    regenDeps.reduce !== reduce ||
    regenDeps.opts !== opts
  ) {
    setRegenDeps({ tab, reduce, opts })
    setRegen(1)
  }

  // Auto-regenerate timer (paused outside the Generator tab, under reduced motion).
  useEffect(() => {
    if (tab !== "generator" || reduce) return
    const id = setInterval(() => {
      setRegen((p) => {
        const next = p - 200 / REGEN_MS
        if (next <= 0) {
          setPw(generatePassword(opts))
          return 1
        }
        return next
      })
    }, 200)
    return () => clearInterval(id)
  }, [tab, reduce, opts])

  function toggleFavorite(id: string) {
    setItems((prev) =>
      prev.map((it) => (it.id === id ? { ...it, favorite: !it.favorite } : it))
    )
  }

  function clearClipboard() {
    const favs = items.filter((it) => it.favorite)
    setItems(favs)
    setActiveId(favs[0]?.id ?? "")
    toast(t("mockup.cleared"))
  }

  function deleteItem(id: string) {
    setItems((prev) => prev.filter((it) => it.id !== id))
    setActiveId((prev) => (prev === id ? "" : prev))
  }

  async function copyText(text: string, id: string) {
    setActiveId(id)
    try {
      await navigator.clipboard.writeText(text)
    } catch {
      /* clipboard may be unavailable in some embeds — still show feedback */
    }
    toast(t("mockup.copied"))
  }

  async function copyPassword() {
    try {
      await navigator.clipboard.writeText(pw)
    } catch {
      /* noop */
    }
    toast(t("mockup.copied"))
  }

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase()
    if (!q) return items
    return items.filter((it) => it.text.toLowerCase().includes(q))
  }, [items, query])

  const favorites = useMemo(() => items.filter((it) => it.favorite), [items])

  const poolEmpty = !(opts.lower || opts.upper || opts.digits || opts.symbols)

  return (
    <div className="relative mx-auto w-full max-w-100">
      {/* Popover caret — points up at the menu-bar item */}
      <div
        aria-hidden
        className="absolute top-0 left-1/2 z-10 -translate-x-1/2 -translate-y-full"
      >
        <div className="relative h-0 w-0 border-x-10 border-b-12 border-r-transparent border-b-border border-l-transparent">
          <div className="absolute top-0.5 left-1/2 h-0 w-0 -translate-x-1/2 border-x-[9px] border-b-11 border-r-transparent border-b-card border-l-transparent" />
        </div>
      </div>

      <div
        role="img"
        aria-label={t("mockup.aria")}
        className="relative flex h-125 w-full min-w-0 flex-col overflow-hidden rounded-2xl border bg-card text-card-foreground shadow-2xl ring-1 shadow-emerald-950/10 ring-black/5"
      >
        {/* Menu-bar strip */}
        <div className="flex items-center justify-between border-b bg-muted/40 px-3 py-2">
          <div className="flex items-center gap-2">
            <div className="relative grid size-6 place-items-center">
              <img
                src="/assets/phulcopy.webp"
                alt=""
                className="size-6 object-contain"
                loading="lazy"
                decoding="async"
              />
              {priv ? (
                <Slash
                  aria-hidden
                  className="absolute inset-0 size-6 text-red-500"
                  strokeWidth={2.5}
                />
              ) : null}
            </div>
            <span className="text-sm font-semibold text-foreground">
              Phulcopy
            </span>
          </div>
          <div className="flex items-center gap-1">
            <button
              type="button"
              onClick={() => setPriv((p) => !p)}
              aria-pressed={priv}
              aria-label={priv ? t("mockup.privateOn") : t("mockup.privateOff")}
              className={cn(
                "grid size-6 place-items-center rounded-md transition-colors",
                priv
                  ? "text-amber-500"
                  : "text-muted-foreground hover:bg-muted hover:text-foreground"
              )}
            >
              {priv ? (
                <EyeOff className="size-4" />
              ) : (
                <Eye className="size-4" />
              )}
            </button>
            <button
              type="button"
              onClick={() => setShowSettings(true)}
              aria-label={t("mockup.header.settings")}
              className="grid size-6 place-items-center rounded-md text-muted-foreground transition-colors hover:bg-muted hover:text-foreground"
            >
              <Settings className="size-4" />
            </button>
          </div>
        </div>

        <Tabs
          value={tab}
          onValueChange={(v) => setTab(v as typeof tab)}
          className="flex min-h-0 flex-1 flex-col p-3"
        >
          <TabsList className="grid w-full grid-cols-3 rounded-lg bg-muted p-1">
            <TabsTrigger
              value="clipboard"
              className="rounded-md data-[state=active]:bg-background data-[state=active]:shadow-sm"
            >
              {t("mockup.tabs.clipboard")}
            </TabsTrigger>
            <TabsTrigger
              value="generator"
              className="rounded-md data-[state=active]:bg-background data-[state=active]:shadow-sm"
            >
              {t("mockup.tabs.generate")}
            </TabsTrigger>
            <TabsTrigger
              value="favorites"
              className="rounded-md data-[state=active]:bg-background data-[state=active]:shadow-sm"
            >
              {t("mockup.tabs.favorites")}
            </TabsTrigger>
          </TabsList>

          {/* Clipboard */}
          <TabsContent
            value="clipboard"
            className="mt-3 flex min-h-0 flex-1 flex-col"
          >
            <motion.div
              initial={reduce ? false : { opacity: 0, y: 6 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: reduce ? 0 : 0.18, ease: "easeOut" }}
              className="flex min-h-0 flex-1 flex-col"
            >
              <div className="relative mb-2 shrink-0">
                <Search className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-muted-foreground" />
                <input
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  placeholder={t("mockup.searchPlaceholder")}
                  aria-label={t("mockup.searchPlaceholder")}
                  className="h-9 w-full rounded-lg border bg-background pr-3 pl-8 text-sm transition-colors outline-none placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-2 focus-visible:ring-ring/40"
                />
              </div>
              <ClipList
                items={filtered}
                activeId={activeId}
                priv={priv}
                emptyTitle={t("mockup.empty.title")}
                emptyHint={t("mockup.empty.hint")}
                emptyIcon={
                  <ClipboardList className="size-8 text-muted-foreground/60" />
                }
                onCopy={copyText}
                onStar={toggleFavorite}
                onDelete={deleteItem}
                reduce={reduce}
              />
            </motion.div>
          </TabsContent>

          {/* Favorites */}
          <TabsContent
            value="favorites"
            className="mt-3 flex min-h-0 flex-1 flex-col"
          >
            <motion.div
              initial={reduce ? false : { opacity: 0, y: 6 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: reduce ? 0 : 0.18, ease: "easeOut" }}
              className="flex min-h-0 flex-1 flex-col"
            >
              <ClipList
                items={favorites}
                activeId={activeId}
                priv={priv}
                emptyTitle={t("mockup.emptyFavorites.title")}
                emptyHint={t("mockup.emptyFavorites.hint")}
                emptyIcon={<Star className="size-8 text-muted-foreground/60" />}
                onCopy={copyText}
                onStar={toggleFavorite}
                onDelete={deleteItem}
                reduce={reduce}
              />
            </motion.div>
          </TabsContent>

          {/* Generator */}
          <TabsContent
            value="generator"
            className="mt-3 flex min-h-0 flex-1 flex-col"
          >
            <motion.div
              initial={reduce ? false : { opacity: 0, y: 6 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: reduce ? 0 : 0.18, ease: "easeOut" }}
              className="flex min-h-0 flex-1 flex-col"
            >
              <div className="scroll-slim min-h-0 flex-1 space-y-4 overflow-y-auto">
                {/* Readout card */}
                <div className="rounded-xl bg-muted/50 p-3">
                  <div className="flex items-center gap-2">
                    <code
                      className="min-w-0 flex-1 truncate font-mono text-lg tracking-tight select-text"
                      aria-label="Generated password"
                    >
                      {reveal ? pw || "—" : maskPassword(pw)}
                    </code>
                    <button
                      type="button"
                      onClick={() => setReveal((r) => !r)}
                      aria-label={
                        reveal
                          ? t("mockup.hidePassword")
                          : t("mockup.showPassword")
                      }
                      className="grid size-8 shrink-0 place-items-center rounded-md text-muted-foreground transition-colors hover:bg-muted hover:text-foreground"
                    >
                      {reveal ? (
                        <EyeOff className="size-4" />
                      ) : (
                        <Eye className="size-4" />
                      )}
                    </button>
                    <button
                      type="button"
                      onClick={copyPassword}
                      aria-label={t("mockup.copyPassword")}
                      className="grid size-8 shrink-0 place-items-center rounded-md bg-brand text-brand-foreground transition-opacity hover:opacity-90"
                    >
                      <Copy className="size-4" />
                    </button>
                  </div>

                  {/* Strength meter */}
                  <div className="mt-2.5 flex items-center gap-2">
                    <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-muted">
                      <motion.div
                        className={cn("h-full rounded-full", stStyle.bar)}
                        initial={false}
                        animate={{ width: `${Math.min(100, bits)}%` }}
                        transition={{
                          duration: reduce ? 0 : 0.4,
                          ease: "easeOut",
                        }}
                      />
                    </div>
                    <span className="font-mono text-[11px] text-muted-foreground tabular-nums">
                      {t("mockup.bits", { n: Math.round(bits) })}
                    </span>
                    <span
                      className={cn("text-[11px] font-semibold", stStyle.text)}
                    >
                      {t(`mockup.strength.${stStyle.label}`)}
                    </span>
                  </div>
                </div>

                {/* Length */}
                <div>
                  <div className="flex items-center justify-between text-xs">
                    <span className="text-muted-foreground">
                      {t("mockup.length")}
                    </span>
                    <span className="font-mono text-muted-foreground tabular-nums">
                      {opts.length}
                    </span>
                  </div>
                  <input
                    type="range"
                    min={8}
                    max={64}
                    value={opts.length}
                    onChange={(e) =>
                      setOpts((o) => ({ ...o, length: Number(e.target.value) }))
                    }
                    className="mt-2 h-1.5 w-full cursor-pointer accent-emerald-500"
                  />
                </div>

                {/* Character sets */}
                <div className="grid grid-cols-2 gap-x-4 gap-y-2">
                  <CharsetToggle
                    label={t("mockup.lowercase")}
                    checked={opts.lower}
                    onChange={(v) => setOpts((o) => ({ ...o, lower: v }))}
                  />
                  <CharsetToggle
                    label={t("mockup.uppercase")}
                    checked={opts.upper}
                    onChange={(v) => setOpts((o) => ({ ...o, upper: v }))}
                  />
                  <CharsetToggle
                    label={t("mockup.digits")}
                    checked={opts.digits}
                    onChange={(v) => setOpts((o) => ({ ...o, digits: v }))}
                  />
                  <CharsetToggle
                    label={t("mockup.symbols")}
                    checked={opts.symbols}
                    onChange={(v) => setOpts((o) => ({ ...o, symbols: v }))}
                  />
                  <CharsetToggle
                    label={t("mockup.excludeAmbiguous")}
                    checked={opts.excludeAmbiguous}
                    onChange={(v) =>
                      setOpts((o) => ({ ...o, excludeAmbiguous: v }))
                    }
                  />
                </div>

                {/* Empty-pool hint */}
                {poolEmpty ? (
                  <p className="text-xs text-orange-500">
                    {t("mockup.poolEmpty")}
                  </p>
                ) : null}

                {/* Regenerate (doubles as auto-regen progress) */}
                <button
                  type="button"
                  onClick={() => setPw(generatePassword(opts))}
                  disabled={poolEmpty}
                  aria-label={t("mockup.regenerate")}
                  className="relative mt-1 h-9 w-full overflow-hidden rounded-lg bg-brand/25 transition-opacity disabled:opacity-50"
                >
                  <span
                    className="absolute inset-y-0 left-0 bg-brand"
                    style={{ width: `${regen * 100}%` }}
                  />
                  <span className="relative flex items-center justify-center gap-1.5 text-sm font-semibold text-white">
                    <RefreshCw className="size-4" />
                    {t("mockup.regenerate")}
                  </span>
                </button>
              </div>
            </motion.div>
          </TabsContent>
        </Tabs>

        {/* Bottom bar — Clear / Quit */}
        <div className="flex items-center justify-between border-t px-3 py-2">
          <button
            type="button"
            onClick={clearClipboard}
            className="inline-flex items-center gap-1.5 rounded-md px-2 py-1 text-[11px] font-medium text-muted-foreground transition-colors hover:bg-muted hover:text-foreground"
          >
            <Trash2 className="size-3.5" />
            {t("mockup.clear")}
          </button>
          <button
            type="button"
            className="inline-flex items-center gap-1.5 rounded-md px-2 py-1 text-[11px] font-medium text-muted-foreground transition-colors hover:bg-muted hover:text-foreground"
          >
            <LogOut className="size-3.5" />
            {t("mockup.quit")}
          </button>
        </div>

        <AnimatePresence>
          {showSettings ? (
            <PopoverSettings
              key="popover-settings"
              onClose={() => setShowSettings(false)}
            />
          ) : null}
        </AnimatePresence>
      </div>
    </div>
  )
}

function ClipList({
  items,
  activeId,
  priv,
  emptyTitle,
  emptyHint,
  emptyIcon,
  onCopy,
  onStar,
  onDelete,
  reduce,
}: {
  items: Item[]
  activeId: string
  priv: boolean
  emptyTitle: string
  emptyHint: string
  emptyIcon: ReactNode
  onCopy: (text: string, id: string) => void
  onStar: (id: string) => void
  onDelete: (id: string) => void
  reduce: boolean | null
}) {
  const { t } = useTranslation()
  if (items.length === 0) {
    return (
      <div className="flex flex-1 flex-col items-center justify-center gap-3 px-6 py-10 text-center">
        {emptyIcon}
        <div className="space-y-1">
          <p className="text-sm font-medium text-muted-foreground">
            {emptyTitle}
          </p>
          <p className="text-xs text-muted-foreground/70">{emptyHint}</p>
        </div>
      </div>
    )
  }
  return (
    <ul className="scroll-slim relative min-h-0 flex-1 space-y-1 overflow-y-auto pr-1">
      <AnimatePresence initial={false}>
        {items.map((it, i) => {
          const active = it.id === activeId
          return (
            <motion.li
              key={it.id}
              layout={!reduce}
              initial={reduce ? false : { opacity: 0, y: 4 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.18 }}
              className={cn(
                "group relative flex items-start gap-3 rounded-lg px-2.5 py-2 transition-colors",
                active ? "bg-accent" : "hover:bg-muted/60"
              )}
            >
              {active ? (
                <span
                  aria-hidden
                  className="absolute inset-y-1.5 left-0 w-0.75 rounded-full bg-brand"
                />
              ) : null}
              <span className="w-5 shrink-0 pt-0.5 text-right text-[11px] font-medium text-muted-foreground">
                {i + 1}
              </span>
              <button
                type="button"
                onClick={() => onCopy(it.text, it.id)}
                className="flex min-w-0 flex-1 flex-col items-start text-left"
              >
                <p className="line-clamp-3 text-[13px] leading-snug">
                  {it.text}
                </p>
                <span className="text-[11px] text-muted-foreground">
                  {it.time}
                </span>
              </button>
              <button
                type="button"
                onClick={() => onStar(it.id)}
                aria-label={it.favorite ? t("mockup.unstar") : t("mockup.star")}
                className={cn(
                  "shrink-0 rounded-md p-1 transition-colors",
                  it.favorite
                    ? "text-amber-400"
                    : "text-muted-foreground/50 opacity-0 group-hover:opacity-100 hover:text-foreground"
                )}
              >
                <Star
                  className="size-4"
                  fill={it.favorite ? "currentColor" : "none"}
                />
              </button>
              <button
                type="button"
                onClick={() => onDelete(it.id)}
                aria-label={t("mockup.delete")}
                className="shrink-0 rounded-md p-1 text-muted-foreground/50 opacity-0 transition-colors group-hover:opacity-100 hover:text-red-500"
              >
                <Trash2 className="size-4" />
              </button>
            </motion.li>
          )
        })}
      </AnimatePresence>
      {priv ? (
        <div className="absolute inset-0 grid place-items-center rounded-lg bg-background/70 backdrop-blur-[1px]">
          <p className="flex items-center gap-1.5 text-xs font-medium text-muted-foreground">
            <Ban className="size-3.5 text-red-500" />
            {t("mockup.privateHint")}
          </p>
        </div>
      ) : null}
    </ul>
  )
}

function CharsetToggle({
  label,
  checked,
  onChange,
}: {
  label: string
  checked: boolean
  onChange: (v: boolean) => void
}) {
  return (
    <div className="flex items-center justify-between gap-2">
      <span className="truncate text-xs text-foreground">{label}</span>
      <button
        type="button"
        role="switch"
        aria-checked={checked}
        aria-label={label}
        onClick={() => onChange(!checked)}
        className={cn(
          "relative inline-flex h-4 w-7 shrink-0 items-center rounded-full transition-colors",
          checked ? "bg-brand" : "bg-muted-foreground/30"
        )}
      >
        <span
          className={cn(
            "inline-block size-3.5 transform rounded-full bg-background shadow transition-transform",
            checked ? "translate-x-3.5" : "translate-x-0.5"
          )}
        />
      </button>
    </div>
  )
}
