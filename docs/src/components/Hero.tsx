import { Apple, Download, ShieldCheck } from "lucide-react"
import { useTranslation } from "react-i18next"

import { PopoverMockup } from "@/components/PopoverMockup"
import { Button } from "@/components/ui/button"
import { SITE } from "@/lib/site"

export function Hero() {
  const { t } = useTranslation()

  return (
    <section id="top" className="relative overflow-hidden">
      {/* background glows */}
      <div aria-hidden className="pointer-events-none absolute inset-0 -z-10">
        <div className="absolute top-[-10%] left-1/2 h-[36rem] w-[36rem] -translate-x-1/2 rounded-full bg-brand/20 blur-[120px] dark:bg-brand/15" />
        <div className="absolute inset-0 bg-[radial-gradient(var(--border)_1px,transparent_1px)] [mask-image:radial-gradient(ellipse_at_center,black,transparent_75%)] [background-size:22px_22px] opacity-40" />
      </div>

      <div className="mx-auto grid max-w-6xl grid-cols-1 items-center gap-10 px-4 pt-14 pb-16 sm:px-6 lg:grid-cols-[1.05fr_0.95fr] lg:gap-8 lg:pt-20 lg:pb-24">
        <div className="text-center lg:text-left">
          <span className="inline-flex items-center gap-1.5 rounded-full border bg-card/60 px-3 py-1 text-xs font-medium text-muted-foreground backdrop-blur">
            <span className="size-1.5 rounded-full bg-brand" />
            {t("hero.badge")}
          </span>

          <h1 className="mt-5 text-5xl font-bold tracking-tight sm:text-6xl">
            {t("hero.title")}
            <span className="mt-1 block font-semibold text-brand">
              {t("hero.subtitle")}
            </span>
          </h1>

          <p className="mx-auto mt-4 max-w-xl text-lg font-medium text-foreground lg:mx-0">
            {t("hero.tagline")}
          </p>
          <p className="mx-auto mt-3 max-w-xl text-base text-muted-foreground lg:mx-0">
            {t("hero.description")}
          </p>

          <div className="mt-7 flex flex-col items-center gap-3 sm:flex-row lg:items-start lg:justify-start">
            <Button
              asChild
              size="lg"
              className="h-12 w-full px-6 text-base sm:w-auto"
            >
              <a href={SITE.releasesLatest}>
                <Download className="size-5" />
                {t("hero.download")}
              </a>
            </Button>
            <span className="inline-flex items-center gap-1.5 rounded-lg border bg-card/60 px-3 py-2 text-sm text-muted-foreground backdrop-blur">
              <Apple className="size-4" />
              {t("hero.requirements")}
            </span>
          </div>

          <p className="mt-4 inline-flex items-center gap-1.5 text-sm text-muted-foreground">
            <ShieldCheck className="size-4 text-brand" />
            {t("hero.local")}
          </p>
        </div>

        <div className="relative">
          <PopoverMockup />
        </div>
      </div>
    </section>
  )
}
