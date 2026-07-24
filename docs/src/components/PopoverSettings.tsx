import { useState } from "react"
import { motion, useReducedMotion } from "framer-motion"
import {
  ArrowLeft,
  ArrowUpRight,
  Globe,
  Minus,
  Plus,
  RefreshCw,
  TriangleAlert,
} from "lucide-react"
import { useTranslation } from "react-i18next"

import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { SITE } from "@/lib/site"
import { cn } from "@/lib/utils"

// Segmented-control look (matches the macOS popover + the main mockup tabs).
const SEG_LIST = "grid w-full grid-cols-3 rounded-lg bg-muted p-1"
const SEG_TRIGGER =
  "rounded-md px-2 py-1 text-xs font-medium transition-colors data-[state=active]:bg-background data-[state=active]:text-foreground data-[state=active]:shadow-sm data-[state=inactive]:text-muted-foreground"

const clamp = (n: number, min: number, max: number) =>
  Math.min(max, Math.max(min, n))

export function PopoverSettings({ onClose }: { onClose: () => void }) {
  const { t } = useTranslation()
  const reduce = useReducedMotion()

  // General — Clipboard Settings
  const [remember, setRemember] = useState(100)
  const [display, setDisplay] = useState(50)
  // General — Privacy / System
  const [privateMode, setPrivateMode] = useState(false)
  const [launchAtLogin, setLaunchAtLogin] = useState(true)
  // General — Password Generator
  const [copiedMessage, setCopiedMessage] = useState(1.0)
  const [closeOnCopy, setCloseOnCopy] = useState(false)
  const [maskByDefault, setMaskByDefault] = useState(false)
  const [autoRegen, setAutoRegen] = useState(false)
  const [interval, setInterval] = useState(30)
  // Updates
  const [autoUpdates, setAutoUpdates] = useState(true)
  const [status, setStatus] = useState<"idle" | "checking" | "uptodate">("idle")

  function checkForUpdates() {
    setStatus("checking")
    window.setTimeout(() => {
      setStatus("uptodate")
    }, 900)
  }

  return (
    <motion.div
      initial={reduce ? false : { opacity: 0, x: "100%" }}
      animate={{ opacity: 1, x: 0 }}
      exit={reduce ? { opacity: 0 } : { opacity: 0, x: "100%" }}
      transition={{ duration: reduce ? 0 : 0.22, ease: "easeOut" }}
      className="absolute inset-0 z-20 flex flex-col bg-card"
    >
      {/* Header */}
      <div className="flex items-center gap-2 border-b px-2 py-2">
        <button
          type="button"
          onClick={onClose}
          aria-label={t("mockup.settings.back")}
          className="inline-flex size-7 items-center justify-center rounded-md text-muted-foreground transition-colors hover:bg-muted hover:text-foreground"
        >
          <ArrowLeft className="size-4" />
        </button>
        <span className="text-sm font-semibold">
          {t("mockup.settings.title")}
        </span>
      </div>

      <Tabs defaultValue="general" className="flex min-h-0 flex-1 flex-col">
        <div className="border-b px-3 py-2">
          <TabsList className={SEG_LIST}>
            <TabsTrigger value="general" className={SEG_TRIGGER}>
              {t("mockup.settings.tabs.general")}
            </TabsTrigger>
            <TabsTrigger value="updates" className={SEG_TRIGGER}>
              {t("mockup.settings.tabs.updates")}
            </TabsTrigger>
            <TabsTrigger value="about" className={SEG_TRIGGER}>
              {t("mockup.settings.tabs.about")}
            </TabsTrigger>
          </TabsList>
        </div>

        <div className="scroll-slim min-h-0 flex-1 overflow-y-auto px-4 py-3 text-sm">
          {/* General */}
          <TabsContent value="general" className="mt-0">
            <Section label={t("mockup.settings.sections.clipboard")}>
              <Row
                title={t("mockup.settings.remember.label")}
                sub={t("mockup.settings.remember.sub")}
              >
                <NumberField
                  value={remember}
                  onChange={(n) => setRemember(clamp(n, 1, 1000))}
                />
              </Row>
              <Row
                title={t("mockup.settings.display.label")}
                sub={t("mockup.settings.display.sub")}
              >
                <NumberField
                  value={display}
                  onChange={(n) => setDisplay(clamp(n, 1, 1000))}
                />
              </Row>
            </Section>

            <Section label={t("mockup.settings.sections.privacy")}>
              <Row
                title={t("mockup.settings.privateMode.label")}
                sub={t("mockup.settings.privateMode.sub")}
              >
                <Toggle checked={privateMode} onChange={setPrivateMode} />
              </Row>
            </Section>

            <Section label={t("mockup.settings.sections.system")}>
              <Row
                title={t("mockup.settings.launchAtLogin.label")}
                sub={t("mockup.settings.launchAtLogin.sub")}
              >
                <Toggle checked={launchAtLogin} onChange={setLaunchAtLogin} />
              </Row>
            </Section>

            <Section label={t("mockup.settings.sections.generator")}>
              <Row
                title={t("mockup.settings.copiedMessage.label")}
                sub={t("mockup.settings.copiedMessage.sub")}
              >
                <Stepper
                  value={copiedMessage}
                  onChange={(v) => setCopiedMessage(clamp(v, 0.5, 5))}
                  min={0.5}
                  max={5}
                  step={0.5}
                  fmt={(v) => `${v.toFixed(1)}s`}
                />
              </Row>
              <Row
                title={t("mockup.settings.closeOnCopy.label")}
                sub={t("mockup.settings.closeOnCopy.sub")}
              >
                <Toggle checked={closeOnCopy} onChange={setCloseOnCopy} />
              </Row>
              <Row
                title={t("mockup.settings.maskByDefault.label")}
                sub={t("mockup.settings.maskByDefault.sub")}
              >
                <Toggle checked={maskByDefault} onChange={setMaskByDefault} />
              </Row>
              <Row
                title={t("mockup.settings.autoRegenerate.label")}
                sub={t("mockup.settings.autoRegenerate.sub")}
              >
                <Toggle checked={autoRegen} onChange={setAutoRegen} />
              </Row>
              <Row
                title={t("mockup.settings.interval.label")}
                sub={t("mockup.settings.interval.sub")}
              >
                <Stepper
                  value={interval}
                  onChange={(v) => setInterval(clamp(v, 10, 60))}
                  min={10}
                  max={60}
                  step={1}
                  fmt={(v) => `${v}s`}
                  disabled={!autoRegen}
                />
              </Row>
            </Section>
          </TabsContent>

          {/* Updates */}
          <TabsContent value="updates" className="mt-0">
            <Section label={t("mockup.settings.sections.updateSettings")}>
              <Row
                title={t("mockup.settings.autoUpdates.label")}
                sub={t("mockup.settings.autoUpdates.sub")}
              >
                <Toggle checked={autoUpdates} onChange={setAutoUpdates} />
              </Row>
            </Section>

            <Section label={t("mockup.settings.sections.updateCheck")}>
              <div className="py-2.5">
                <p className="text-xs text-muted-foreground">
                  {t("mockup.settings.currentVersion")}: {SITE.version}
                </p>
                <button
                  type="button"
                  onClick={checkForUpdates}
                  disabled={status === "checking"}
                  className="mt-2.5 flex h-8 w-full items-center justify-center gap-1.5 rounded-md bg-brand text-xs font-medium text-brand-foreground transition-opacity hover:opacity-90 disabled:opacity-60"
                >
                  <RefreshCw className="size-3.5" />
                  {status === "checking"
                    ? t("mockup.settings.checking")
                    : t("mockup.settings.checkButton")}
                </button>
                {status === "uptodate" ? (
                  <p className="mt-2 text-xs text-emerald-500">
                    {t("mockup.settings.upToDate")}
                  </p>
                ) : null}
              </div>
            </Section>
          </TabsContent>

          {/* About */}
          <TabsContent value="about" className="mt-0">
            <div className="flex items-start gap-4 pt-2">
              <div className="grid size-20 shrink-0 place-items-center rounded-xl bg-blue-500/10">
                <img
                  src="/assets/phulcopy.webp"
                  alt=""
                  className="size-16 rounded-xl object-contain"
                  width={64}
                  height={64}
                />
              </div>
              <div className="min-w-0 pt-1">
                <p className="text-lg font-bold text-foreground">{SITE.name}</p>
                <p className="mt-0.5 text-sm text-muted-foreground">
                  {t("mockup.settings.about.tagline")}
                </p>
                <p className="mt-2 text-xs text-foreground">
                  {t("mockup.settings.about.version", {
                    version: SITE.version,
                  })}
                </p>
                <p className="mt-1 text-[11px] text-muted-foreground">
                  {t("mockup.settings.about.copyright")}
                </p>
              </div>
            </div>

            <div className="my-4 border-t" />

            <Section label={t("mockup.settings.sections.resources")}>
              <LinkRow
                icon={<Globe className="size-4" />}
                title={t("mockup.settings.links.website")}
                subtitle={t("mockup.settings.links.websiteSub")}
              />
              <LinkRow
                icon={<TriangleAlert className="size-4" />}
                title={t("mockup.settings.links.reportIssues")}
                subtitle={t("mockup.settings.links.reportIssuesSub")}
              />
            </Section>
          </TabsContent>
        </div>
      </Tabs>
    </motion.div>
  )
}

function Section({
  label,
  children,
}: {
  label: string
  children: React.ReactNode
}) {
  if (!label) return <div className="mt-5 first:mt-0">{children}</div>
  return (
    <div className="mt-5 first:mt-0">
      <p className="mb-2 text-sm font-semibold text-foreground">{label}</p>
      <div className="divide-y divide-border">{children}</div>
    </div>
  )
}

function Row({
  title,
  sub,
  children,
}: {
  title: string
  sub?: string
  children: React.ReactNode
}) {
  return (
    <div className="flex items-center justify-between gap-3 py-2.5">
      <div className="min-w-0">
        <p className="text-sm leading-tight font-medium">{title}</p>
        {sub ? (
          <p className="mt-0.5 text-xs leading-snug text-muted-foreground">
            {sub}
          </p>
        ) : null}
      </div>
      <div className="shrink-0">{children}</div>
    </div>
  )
}

function Toggle({
  checked,
  onChange,
  disabled,
}: {
  checked: boolean
  onChange: (v: boolean) => void
  disabled?: boolean
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className={cn(
        "relative inline-flex h-5 w-9 shrink-0 items-center rounded-full transition-colors",
        checked ? "bg-brand" : "bg-muted-foreground/25",
        disabled && "opacity-40"
      )}
    >
      <span
        className={cn(
          "inline-block size-4 transform rounded-full bg-background shadow transition-transform",
          checked ? "translate-x-4" : "translate-x-0.5"
        )}
      />
    </button>
  )
}

function NumberField({
  value,
  onChange,
}: {
  value: number
  onChange: (n: number) => void
}) {
  return (
    <input
      type="number"
      min={1}
      max={1000}
      value={value}
      onChange={(e) => onChange(Math.round(Number(e.target.value) || 0))}
      className="h-8 w-16 rounded-md border bg-background px-2 text-right text-sm tabular-nums outline-none focus-visible:border-ring focus-visible:ring-2 focus-visible:ring-ring/40"
    />
  )
}

function Stepper({
  value,
  onChange,
  min,
  max,
  step,
  fmt,
  disabled,
}: {
  value: number
  onChange: (v: number) => void
  min: number
  max: number
  step: number
  fmt: (v: number) => string
  disabled?: boolean
}) {
  const round = (n: number) => Math.round(n * 10) / 10
  return (
    <div
      className={cn(
        "flex items-center gap-1",
        disabled && "pointer-events-none opacity-40"
      )}
    >
      <button
        type="button"
        aria-label="decrement"
        onClick={() => onChange(clamp(round(value - step), min, max))}
        className="grid size-6 place-items-center rounded-md border bg-background text-muted-foreground transition-colors hover:text-foreground"
      >
        <Minus className="size-3" />
      </button>
      <span className="w-10 text-right font-mono text-xs tabular-nums">
        {fmt(value)}
      </span>
      <button
        type="button"
        aria-label="increment"
        onClick={() => onChange(clamp(round(value + step), min, max))}
        className="grid size-6 place-items-center rounded-md border bg-background text-muted-foreground transition-colors hover:text-foreground"
      >
        <Plus className="size-3" />
      </button>
    </div>
  )
}

function LinkRow({
  icon,
  title,
  subtitle,
}: {
  icon: React.ReactNode
  title: string
  subtitle: string
}) {
  return (
    <div className="flex cursor-default items-center gap-3 rounded-lg bg-muted/40 px-3 py-2">
      <span className="grid size-5 place-items-center text-muted-foreground">
        {icon}
      </span>
      <span className="min-w-0 flex-1">
        <span className="block text-sm text-foreground">{title}</span>
        <span className="block text-xs text-muted-foreground">{subtitle}</span>
      </span>
      <ArrowUpRight className="size-4 shrink-0 text-muted-foreground/60" />
    </div>
  )
}
