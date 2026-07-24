import { useEffect, useMemo, useRef } from "react"
import { motion, useReducedMotion } from "framer-motion"
import DOMPurify from "dompurify"
import { marked } from "marked"
import { ArrowLeft, ExternalLink, Package } from "lucide-react"
import { useTranslation } from "react-i18next"

// import { LanguageSwitcher } from "@/components/LanguageSwitcher"
import { ThemeToggle } from "@/components/ThemeToggle"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { useChangelog } from "@/hooks/useChangelog"
import { goBack, navigate } from "@/lib/router"
import { SITE } from "@/lib/site"

marked.setOptions({ async: false, gfm: true, breaks: false })

const BODY_CLASS =
  "changelog text-sm text-muted-foreground [&_a]:text-brand [&_a]:underline [&_code]:rounded [&_code]:bg-muted [&_code]:px-1 [&_code]:py-0.5 [&_code]:font-mono [&_code]:text-xs [&_h3]:mb-1 [&_h3]:mt-3 [&_h3]:text-sm [&_h3]:font-semibold [&_h3]:text-foreground [&_li]:my-0.5 [&_ul]:my-1 [&_ul]:list-disc [&_ul]:pl-5"

export function ChangelogPage() {
  const { t, i18n } = useTranslation()
  const { releases, live } = useChangelog()
  const reduce = useReducedMotion()
  const mainRef = useRef<HTMLElement>(null)

  // Focus the page on entry so keyboard + screen-reader users land here.
  useEffect(() => {
    mainRef.current?.focus()
  }, [])

  const fmtDate = useMemo(
    () => (date: string | null) => {
      if (!date) return null
      try {
        return new Intl.DateTimeFormat(i18n.language, {
          year: "numeric",
          month: "short",
          day: "numeric",
        }).format(new Date(date))
      } catch {
        return null
      }
    },
    [i18n.language]
  )

  // Release notes are first-party (committed snapshot or the project's own
  // GitHub releases). Sanitize with DOMPurify to harden against injected markup.
  function renderBody(body: string) {
    return {
      __html: DOMPurify.sanitize(marked.parse(body || "") as string, {
        USE_PROFILES: { html: true },
      }),
    }
  }

  return (
    <>
      {/* Sticky back-bar header (replaces the landing Nav on this route) */}
      <header className="sticky top-0 z-50 w-full border-b bg-background/80 backdrop-blur supports-backdrop-filter:bg-background/60">
        <div className="mx-auto flex h-16 max-w-6xl items-center gap-2 px-4 sm:px-6">
          <Button
            variant="ghost"
            size="sm"
            onClick={() => goBack("/")}
            className="-ml-2 h-9 gap-1.5 px-2 text-muted-foreground hover:text-foreground"
            aria-label={t("changelog.back")}
          >
            <ArrowLeft className="size-4" />
            <span className="hidden sm:inline">{t("changelog.back")}</span>
          </Button>

          <button
            type="button"
            onClick={() => navigate("/")}
            className="flex items-center gap-2 rounded-md"
          >
            <img
              src="/assets/phulcopy.webp"
              alt=""
              className="size-7 rounded-[7px]"
              width={28}
              height={28}
            />
            <span className="text-base font-semibold tracking-tight">
              {SITE.name}
            </span>
          </button>

          <div className="ml-auto flex items-center gap-1">
            {/* <LanguageSwitcher /> */}
            <ThemeToggle />
          </div>
        </div>
      </header>

      <main
        id="main"
        ref={mainRef}
        tabIndex={-1}
        className="min-h-[60vh] scroll-mt-20 py-16 outline-none sm:py-20"
      >
        <div className="mx-auto max-w-3xl px-4 sm:px-6">
          {/* Left-aligned hero */}
          <p className="text-sm font-semibold tracking-wider text-brand uppercase">
            {t("changelog.eyebrow")}
          </p>
          <h1 className="mt-2 text-3xl font-bold tracking-tight sm:text-4xl">
            {t("changelog.title")}
          </h1>
          <p className="mt-3 text-muted-foreground">
            {t("changelog.subtitle")}
          </p>

          {!live ? (
            <p className="mt-6 max-w-md rounded-lg border bg-muted/40 px-4 py-2 text-xs text-muted-foreground">
              {t("changelog.offline")}
            </p>
          ) : null}

          {/* Release cards */}
          <div className="mt-10 space-y-4">
            {releases.map((r, i) => {
              const date = fmtDate(r.date)
              return (
                <motion.article
                  key={r.tag}
                  initial={reduce ? false : { opacity: 0, y: 8 }}
                  animate={{ opacity: 1, y: 0 }}
                  transition={{
                    duration: reduce ? 0 : 0.3,
                    delay: reduce ? 0 : Math.min(i * 0.05, 0.3),
                    ease: "easeOut",
                  }}
                  className="rounded-2xl border bg-card p-5 sm:p-6"
                >
                  <header className="flex flex-wrap items-center gap-2">
                    <Package className="size-4 text-brand" />
                    <h2 className="font-mono text-base font-semibold">
                      {r.version}
                    </h2>
                    {i === 0 ? (
                      <Badge className="bg-brand text-brand-foreground">
                        {t("changelog.latest")}
                      </Badge>
                    ) : null}
                    {r.prerelease ? (
                      <Badge variant="secondary">pre-release</Badge>
                    ) : null}
                    {date ? (
                      <span className="ml-auto text-xs text-muted-foreground">
                        {date}
                      </span>
                    ) : null}
                  </header>

                  <div
                    className={BODY_CLASS}
                    dangerouslySetInnerHTML={renderBody(r.body)}
                  />

                  <footer className="mt-4 flex flex-wrap items-center gap-3 border-t pt-3 text-sm">
                    <a
                      href={r.htmlUrl}
                      target="_blank"
                      rel="noreferrer"
                      className="inline-flex items-center gap-1 text-brand hover:underline"
                    >
                      {t("changelog.viewRelease")}
                      <ExternalLink className="size-3.5" />
                    </a>
                    {r.dmgUrl ? (
                      <a
                        href={r.dmgUrl}
                        className="inline-flex items-center gap-1 text-muted-foreground hover:text-foreground hover:underline"
                      >
                        .dmg
                      </a>
                    ) : null}
                  </footer>
                </motion.article>
              )
            })}
          </div>
        </div>
      </main>
    </>
  )
}
