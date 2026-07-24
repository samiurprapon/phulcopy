import {
  ArrowRight,
  Ban,
  ClipboardList,
  Database,
  KeyRound,
  RefreshCw,
  Search,
  Sparkles,
  Star,
  type LucideIcon,
} from "lucide-react"
import { useTranslation } from "react-i18next"

import { navigate, routeHref } from "@/lib/router"

type FeatureKey =
  | "history"
  | "search"
  | "persist"
  | "favorites"
  | "private"
  | "generator"
  | "native"
  | "updates"

const ITEMS: { key: FeatureKey; icon: LucideIcon }[] = [
  { key: "history", icon: ClipboardList },
  { key: "search", icon: Search },
  { key: "persist", icon: Database },
  { key: "favorites", icon: Star },
  { key: "private", icon: Ban },
  { key: "generator", icon: KeyRound },
  { key: "native", icon: Sparkles },
  { key: "updates", icon: RefreshCw },
]

export function Features() {
  const { t } = useTranslation()

  return (
    <section id="features" className="scroll-mt-20 py-16 sm:py-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <div className="mx-auto max-w-2xl text-center">
          <p className="text-sm font-semibold tracking-wider text-brand uppercase">
            {t("features.eyebrow")}
          </p>
          <h2 className="mt-2 text-3xl font-bold tracking-tight sm:text-4xl">
            {t("features.title")}
          </h2>
          <p className="mt-3 text-muted-foreground">{t("features.subtitle")}</p>
        </div>

        <div className="mt-12 grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {ITEMS.map(({ key, icon: Icon }) => (
            <div
              key={key}
              className="group rounded-2xl border bg-card p-5 transition-shadow hover:shadow-lg hover:shadow-emerald-950/5"
            >
              <div className="grid size-10 place-items-center rounded-xl bg-brand/10 text-brand transition-colors group-hover:bg-brand group-hover:text-brand-foreground">
                <Icon className="size-5" />
              </div>
              <h3 className="mt-4 font-semibold">
                {t(`features.items.${key}.title`)}
              </h3>
              <p className="mt-1.5 text-sm text-muted-foreground">
                {t(`features.items.${key}.desc`)}
              </p>
            </div>
          ))}
        </div>

        <div className="mt-8 flex justify-end">
          <a
            href={routeHref("/changelog")}
            onClick={(e) => {
              e.preventDefault()
              navigate("/changelog")
            }}
            className="inline-flex items-center gap-1.5 text-sm font-medium text-brand transition-colors hover:underline"
          >
            {t("nav.changelog")}
            <ArrowRight className="size-4" />
          </a>
        </div>
      </div>
    </section>
  )
}
