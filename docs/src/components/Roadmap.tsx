import {
  ArrowRight,
  Check,
  Circle,
  Film,
  GitBranch,
  GitFork,
  Globe,
  KeyRound,
  LayoutGrid,
  Loader2,
  Lock,
  RefreshCw,
  Smartphone,
  Tv,
  type LucideIcon,
} from "lucide-react"
import { useTranslation } from "react-i18next"

import { navigate, routeHref } from "@/lib/router"
import { cn } from "@/lib/utils"

type Status = "shipped" | "progress" | "planned"

type MilestoneId =
  | "autoupdate"
  | "generator"
  | "vault"
  | "ci"
  | "pinterest"
  | "worker"
  | "opensource"

type Milestone = {
  id: MilestoneId
  version: string | null
  status: Status
  icon: LucideIcon
}

// Version-ordered: the chronological development story, top → bottom.
const ROADMAP: Milestone[] = [
  { id: "autoupdate", version: "0.4", status: "shipped", icon: RefreshCw },
  { id: "generator", version: "0.5", status: "shipped", icon: KeyRound },
  { id: "vault", version: "0.6", status: "progress", icon: Lock },
  { id: "ci", version: "0.7", status: "shipped", icon: GitBranch },
  { id: "pinterest", version: "0.8", status: "planned", icon: LayoutGrid },
  { id: "worker", version: "1.0.0", status: "planned", icon: Globe },
  { id: "opensource", version: null, status: "planned", icon: GitFork },
]

// Sub-items for the Pinterest-style vault milestone (planned, v0.8).
const PINTEREST_CHILDREN = [
  { id: "youtube", icon: Tv },
  { id: "reels", icon: Film },
  { id: "iphone", icon: Smartphone },
] as const

// Node = the dot on the timeline rail. Color + icon + (card) text badge convey
// status three ways, so it never relies on color alone.
const NODE: Record<Status, { cls: string; Icon: LucideIcon }> = {
  shipped: {
    cls: "border-brand bg-brand text-brand-foreground",
    Icon: Check,
  },
  progress: {
    cls: "border-amber-500 bg-amber-500 text-white motion-safe:animate-pulse",
    Icon: Loader2,
  },
  planned: {
    cls: "border-border bg-background text-muted-foreground",
    Icon: Circle,
  },
}

const BADGE: Record<Status, { dot: string; text: string }> = {
  shipped: { dot: "bg-brand", text: "bg-brand/10 text-brand" },
  progress: {
    dot: "bg-amber-500",
    text: "bg-amber-500/10 text-amber-600 dark:text-amber-400",
  },
  planned: {
    dot: "bg-muted-foreground/40",
    text: "bg-muted text-muted-foreground",
  },
}

const STATUS_KEY: Record<Status, "shipped" | "inProgress" | "planned"> = {
  shipped: "shipped",
  progress: "inProgress",
  planned: "planned",
}

export function Roadmap() {
  const { t } = useTranslation()

  const total = ROADMAP.length
  const shipped = ROADMAP.filter((m) => m.status === "shipped").length
  const progress = ROADMAP.filter((m) => m.status === "progress").length
  const planned = total - shipped - progress
  const pct = (n: number) => `${(n / total) * 100}%`
  const label = t("roadmap.progress.label", { shipped, total })

  return (
    <section id="roadmap" className="scroll-mt-20 py-16 sm:py-20">
      <div className="mx-auto max-w-5xl px-4 sm:px-6">
        <div className="mx-auto max-w-2xl text-center">
          <p className="text-sm font-semibold tracking-wider text-brand uppercase">
            {t("roadmap.eyebrow")}
          </p>
          <h2 className="mt-2 text-3xl font-bold tracking-tight sm:text-4xl">
            {t("roadmap.title")}
          </h2>
          <p className="mt-3 text-muted-foreground">{t("roadmap.subtitle")}</p>
        </div>

        {/* Progress summary */}
        <div className="mt-10">
          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
            <p className="text-sm font-medium">{label}</p>
            <ul className="flex flex-wrap items-center gap-x-4 gap-y-1.5 text-xs text-muted-foreground">
              <Legend dot="bg-brand" label={t("roadmap.progress.shipped")} />
              <Legend dot="bg-amber-500" label={t("roadmap.progress.inProgress")} />
              <Legend
                dot="bg-muted-foreground/40"
                label={t("roadmap.progress.planned")}
              />
            </ul>
          </div>
          <div
            className="mt-3 flex h-2 w-full overflow-hidden rounded-full bg-muted"
            role="img"
            aria-label={label}
          >
            <div className="bg-brand" style={{ width: pct(shipped) }} />
            <div className="bg-amber-500" style={{ width: pct(progress) }} />
            <div className="bg-muted-foreground/25" style={{ width: pct(planned) }} />
          </div>
        </div>

        {/* Timeline */}
        <ol className="relative mt-12">
          <span
            aria-hidden
            className="absolute left-[18px] top-2 bottom-2 w-px bg-border sm:left-5"
          />
          {ROADMAP.map((m) => {
            const node = NODE[m.status]
            const badge = BADGE[m.status]
            const Icon = m.icon
            const NodeIcon = node.Icon
            return (
              <li
                key={m.id}
                className="relative flex items-start gap-4 pb-5 last:pb-0 sm:gap-6"
              >
                <span
                  aria-hidden
                  className={cn(
                    "relative z-10 grid size-9 shrink-0 place-items-center rounded-full border-2 sm:size-10",
                    node.cls
                  )}
                >
                  <NodeIcon className="size-4" />
                </span>

                <article className="min-w-0 flex-1 rounded-2xl border bg-card p-5">
                  <div className="flex items-start gap-3">
                    <span className="grid size-9 shrink-0 place-items-center rounded-xl bg-brand/10 text-brand">
                      <Icon className="size-5" />
                    </span>
                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-center gap-x-2.5 gap-y-1">
                        <h3 className="font-semibold">
                          {t(`roadmap.items.${m.id}.title`)}
                        </h3>
                        <span className="rounded-full border px-2 py-0.5 text-xs text-muted-foreground">
                          {m.version
                            ? `v${m.version}`
                            : t(`roadmap.items.${m.id}.when`)}
                        </span>
                      </div>
                      <p className="mt-1.5 text-sm text-muted-foreground">
                        {t(`roadmap.items.${m.id}.desc`)}
                      </p>
                    </div>
                    <span
                      className={cn(
                        "inline-flex shrink-0 items-center gap-1.5 rounded-full px-2.5 py-1 text-xs font-medium",
                        badge.text
                      )}
                    >
                      <span className={cn("size-1.5 rounded-full", badge.dot)} />
                      {t(`roadmap.progress.${STATUS_KEY[m.status]}`)}
                    </span>
                  </div>

                  {m.id === "pinterest" ? (
                    <ul className="mt-3 divide-y divide-border rounded-lg border">
                      {PINTEREST_CHILDREN.map((c) => {
                        const CIcon = c.icon
                        return (
                          <li
                            key={c.id}
                            className="flex items-center gap-3 px-3 py-2.5 text-sm"
                          >
                            <CIcon className="size-4 shrink-0 text-muted-foreground" />
                            <span className="flex-1">
                              {t(`roadmap.items.pinterest.children.${c.id}.title`)}
                            </span>
                            {c.id === "iphone" ? (
                              <span className="rounded-full bg-amber-500/10 px-2 py-0.5 text-xs font-medium text-amber-600 dark:text-amber-400">
                                {t("roadmap.items.pinterest.children.iphone.beta")}
                              </span>
                            ) : null}
                          </li>
                        )
                      })}
                    </ul>
                  ) : null}
                </article>
              </li>
            )
          })}
        </ol>

        <div className="mt-8 flex justify-end">
          <a
            href={routeHref("/changelog")}
            onClick={(e) => {
              e.preventDefault()
              navigate("/changelog")
            }}
            className="inline-flex items-center gap-1.5 text-sm font-medium text-brand transition-colors hover:underline"
          >
            {t("roadmap.changelogLink")}
            <ArrowRight className="size-4" />
          </a>
        </div>
      </div>
    </section>
  )
}

function Legend({ dot, label }: { dot: string; label: string }) {
  return (
    <li className="inline-flex items-center gap-1.5">
      <span className={cn("size-2 rounded-full", dot)} />
      {label}
    </li>
  )
}
