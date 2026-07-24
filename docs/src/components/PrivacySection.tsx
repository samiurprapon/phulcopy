import { Ban, HardDrive } from "lucide-react"
import { useTranslation } from "react-i18next"

export function PrivacySection() {
  const { t } = useTranslation()

  return (
    <section id="privacy" className="scroll-mt-20 py-16 sm:py-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <div className="mx-auto max-w-2xl text-center">
          <p className="text-sm font-semibold tracking-wider text-brand uppercase">
            {t("privacy.eyebrow")}
          </p>
          <h2 className="mt-2 text-3xl font-bold tracking-tight sm:text-4xl">
            {t("privacy.title")}
          </h2>
          <p className="mt-3 text-muted-foreground">{t("privacy.subtitle")}</p>
        </div>

        <div className="relative mt-12 grid grid-cols-1 gap-4 overflow-hidden md:grid-cols-2">
          <img
            src="/assets/phulcopy.webp"
            alt=""
            aria-hidden
            className="pointer-events-none absolute -top-16 -right-10 hidden w-44 rotate-12 opacity-[0.06] select-none md:block"
            loading="lazy"
            decoding="async"
          />
          <Card
            icon={<HardDrive className="size-5" />}
            title={t("privacy.local.title")}
            desc={t("privacy.local.desc")}
          />
          <Card
            icon={<Ban className="size-5" />}
            title={t("privacy.privateMode.title")}
            desc={t("privacy.privateMode.desc")}
          />
        </div>
      </div>
    </section>
  )
}

function Card({
  icon,
  title,
  desc,
}: {
  icon: React.ReactNode
  title: string
  desc: string
}) {
  return (
    <div className="rounded-2xl border bg-card p-6">
      <div className="grid size-10 place-items-center rounded-xl bg-brand/10 text-brand">
        {icon}
      </div>
      <h3 className="mt-4 text-lg font-semibold">{title}</h3>
      <p className="mt-2 text-sm text-muted-foreground">{desc}</p>
    </div>
  )
}
