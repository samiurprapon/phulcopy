import { useTranslation } from "react-i18next"

import { navigate, routeHref } from "@/lib/router"
import { SITE } from "@/lib/site"

const NAV = [
  { href: "/#features", key: "footer.nav.features" },
  { href: "/#privacy", key: "footer.nav.privacy" },
  { href: "/#install", key: "footer.nav.install" },
  { href: "/changelog", key: "footer.nav.changelog" },
]

export function Footer() {
  const { t } = useTranslation()

  const onNav = (e: React.MouseEvent, href: string) => {
    e.preventDefault()
    navigate(href)
  }

  return (
    <footer className="border-t">
      <div className="mx-auto max-w-6xl px-4 py-6 sm:px-6">
        <div className="flex flex-col gap-8 md:flex-row md:items-start md:justify-between">
          <div className="max-w-sm">
            <div className="flex items-center gap-2">
              <img
                src="/assets/phulcopy.webp"
                alt=""
                className="size-7 rounded-[7px]"
                width={28}
                height={28}
              />
              <span className="font-semibold tracking-tight">{SITE.name}</span>
            </div>
            <p className="mt-3 text-sm text-muted-foreground">
              {t("footer.tagline")}
            </p>
          </div>

          <nav className="flex flex-wrap gap-x-6 gap-y-2">
            {NAV.map((l) => (
              <a
                key={l.href}
                href={routeHref(l.href)}
                onClick={(e) => onNav(e, l.href)}
                className="text-sm text-muted-foreground transition-colors hover:text-foreground"
              >
                {t(l.key)}
              </a>
            ))}
          </nav>
        </div>
      </div>
    </footer>
  )
}
