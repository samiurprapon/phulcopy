import { Download, FolderOpen, MonitorSmartphone, Terminal } from "lucide-react"
import { useTranslation } from "react-i18next"
import { toast } from "sonner"

import { Button } from "@/components/ui/button"

const XATTR_CMD = "xattr -dr com.apple.quarantine /Applications/Phulcopy.app"

export function InstallSteps() {
  const { t } = useTranslation()
  const steps = [0, 1, 2] as const

  const icons = [
    <Download key="0" className="size-5" />,
    <FolderOpen key="1" className="size-5" />,
    <MonitorSmartphone key="2" className="size-5" />,
  ]

  async function copyCmd() {
    try {
      await navigator.clipboard.writeText(XATTR_CMD)
    } catch {
      /* noop */
    }
    toast(t("mockup.copied"))
  }

  return (
    <section
      id="install"
      className="scroll-mt-20 border-t bg-muted/30 py-16 sm:py-20"
    >
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <div className="mx-auto max-w-2xl text-center">
          <p className="text-sm font-semibold tracking-wider text-brand uppercase">
            {t("install.eyebrow")}
          </p>
          <h2 className="mt-2 text-3xl font-bold tracking-tight sm:text-4xl">
            {t("install.title")}
          </h2>
          <p className="mt-3 text-muted-foreground">{t("install.subtitle")}</p>
        </div>

        <ol className="mt-12 grid grid-cols-1 gap-4 md:grid-cols-3">
          {steps.map((i) => (
            <li key={i} className="relative rounded-2xl border bg-card p-6">
              <span className="absolute top-5 right-5 text-4xl font-bold text-brand/15">
                {i + 1}
              </span>
              <div className="grid size-10 place-items-center rounded-xl bg-brand/10 text-brand">
                {icons[i]}
              </div>
              <h3 className="mt-4 font-semibold">
                {t(`install.steps.${i}_title`)}
              </h3>
              <p className="mt-1.5 text-sm text-muted-foreground">
                {t(`install.steps.${i}_desc`)}
              </p>
            </li>
          ))}
        </ol>

        <div className="mt-6 rounded-2xl border border-amber-500/30 bg-amber-500/5 p-6">
          <h3 className="flex items-center gap-2 font-semibold">
            <Terminal className="size-4 text-amber-500" />
            {t("install.gatekeeper.title")}
          </h3>
          <p className="mt-2 text-sm text-muted-foreground">
            {t("install.gatekeeper.desc")}
          </p>
          <p className="mt-3 text-sm text-foreground/90">
            {t("install.gatekeeper.finder")}
          </p>
          <div className="mt-3">
            <p className="mb-1.5 text-xs text-muted-foreground">
              {t("install.gatekeeper.terminal")}
            </p>
            <div className="flex items-center gap-2 rounded-lg border bg-background p-1.5 pl-3">
              <code className="min-w-0 flex-1 truncate font-mono text-xs">
                {XATTR_CMD}
              </code>
              <Button
                variant="ghost"
                size="sm"
                className="h-7 shrink-0 gap-1 text-xs"
                onClick={copyCmd}
              >
                <Terminal className="size-3.5" />
                Copy
              </Button>
            </div>
          </div>
        </div>
      </div>
    </section>
  )
}
