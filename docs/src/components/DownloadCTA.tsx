import { Download } from "lucide-react"
import { useTranslation } from "react-i18next"

import { Button } from "@/components/ui/button"
import { SITE } from "@/lib/site"

export function DownloadCTA() {
  const { t } = useTranslation()

  return (
    <section className="px-4 py-16 sm:px-6 sm:py-20">
      <div className="relative mx-auto max-w-5xl overflow-hidden rounded-3xl border border-brand/20 bg-linear-to-br from-brand/10 via-brand/5 to-transparent px-6 py-14 text-center sm:px-12">
        <img
          src="/assets/phulcopy.webp"
          alt=""
          aria-hidden
          className="pointer-events-none absolute -top-10 -right-8 w-40 opacity-10 select-none dark:opacity-[0.08]"
          loading="lazy"
          decoding="async"
        />
        <h2 className="text-3xl font-bold tracking-tight sm:text-4xl">
          {t("download.title")}
        </h2>
        <p className="mx-auto mt-3 max-w-md text-muted-foreground">
          {t("download.subtitle")}
        </p>
        <div className="mt-7 flex flex-col items-center gap-3">
          <Button asChild size="lg" className="h-12 px-8 text-base">
            <a href={SITE.releasesLatest}>
              <Download className="size-5" />
              {t("download.btn")}
            </a>
          </Button>
          <p className="text-xs text-muted-foreground">{t("download.note")}</p>
        </div>
      </div>
    </section>
  )
}
