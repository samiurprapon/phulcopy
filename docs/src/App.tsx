import { useEffect } from "react"
import { useTranslation } from "react-i18next"

import { ChangelogPage } from "@/components/ChangelogPage"
import { DownloadCTA } from "@/components/DownloadCTA"
import { Features } from "@/components/Features"
import { Footer } from "@/components/Footer"
import { GeneratorShowcase } from "@/components/GeneratorShowcase"
import { Hero } from "@/components/Hero"
import { InstallSteps } from "@/components/InstallSteps"
import { Nav } from "@/components/Nav"
import { PrivacySection } from "@/components/PrivacySection"
import { Toaster } from "@/components/ui/sonner"
import { TooltipProvider } from "@/components/ui/tooltip"
import { consumePendingScroll, getPath, useRoute } from "@/lib/router"

function skipToMain(e: React.MouseEvent) {
  e.preventDefault()
  const el = document.getElementById("main")
  el?.focus()
  el?.scrollIntoView()
}

export function App() {
  const { t } = useTranslation()
  const route = useRoute()

  // Scroll to a section when landing on "/": either a cross-page pending
  // target (footer "Features" on the changelog page → home + scroll) or the
  // current hash. Required because the element isn't in the DOM at navigate
  // time on the changelog route; we scroll after the home view commits.
  useEffect(() => {
    const scrollToHash = () => {
      if (getPath() !== "/") {
        consumePendingScroll()
        return
      }
      const id =
        consumePendingScroll() ?? window.location.hash.replace(/^#/, "")
      if (!id) return
      requestAnimationFrame(() => {
        if (id === "top") {
          window.scrollTo({ top: 0 })
          return
        }
        document.getElementById(id)?.scrollIntoView({ block: "start" })
      })
    }
    scrollToHash()
    window.addEventListener("app-route", scrollToHash)
    window.addEventListener("popstate", scrollToHash)
    window.addEventListener("hashchange", scrollToHash)
    return () => {
      window.removeEventListener("app-route", scrollToHash)
      window.removeEventListener("popstate", scrollToHash)
      window.removeEventListener("hashchange", scrollToHash)
    }
  }, [])

  const isChangelog = route === "/changelog"

  return (
    <TooltipProvider delayDuration={200}>
      <a
        href="#main"
        onClick={skipToMain}
        className="sr-only focus:not-sr-only focus:absolute focus:top-4 focus:left-4 focus:z-100 focus:rounded-md focus:border focus:bg-background focus:px-4 focus:py-2 focus:shadow-lg"
      >
        {t("common.skipToContent")}
      </a>

      {isChangelog ? (
        <ChangelogPage />
      ) : (
        <>
          <Nav />
          <main id="main" tabIndex={-1} className="outline-none">
            <Hero />
            <Features />
            <GeneratorShowcase />
            <PrivacySection />
            <InstallSteps />
            <DownloadCTA />
          </main>
        </>
      )}

      <Footer />

      <Toaster richColors closeButton position="bottom-center" />
    </TooltipProvider>
  )
}

export default App
