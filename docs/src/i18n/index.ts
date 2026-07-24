import i18n from "i18next"
import { initReactI18next } from "react-i18next"
import LanguageDetector from "i18next-browser-languagedetector"

import en from "./locales/en.json"
import bn from "./locales/bn.json"

export const LANGUAGES = [
  { code: "en", label: "English", short: "EN" },
  { code: "bn", label: "বাংলা", short: "বাং" },
] as const

export type LanguageCode = (typeof LANGUAGES)[number]["code"]

i18n
  .use(LanguageDetector)
  .use(initReactI18next)
  .init({
    resources: {
      en: { translation: en },
      bn: { translation: bn },
    },
    fallbackLng: "en",
    supportedLngs: ["en", "bn"],
    nonExplicitSupportedLngs: true,
    interpolation: { escapeValue: false },
    detection: {
      order: ["localStorage", "navigator"],
      lookupLocalStorage: "lang",
      caches: ["localStorage"],
    },
  })

function syncHtmlLang(lng: string) {
  if (typeof document !== "undefined") {
    document.documentElement.lang = lng.split("-")[0] ?? "en"
  }
}

// Bengali font subsets are large (~280KB); load them only when Bangla is active.
let bnFontLoaded = false
async function ensureBengaliFont(lng: string) {
  if (!lng?.startsWith("bn") || bnFontLoaded) return
  bnFontLoaded = true
  try {
    await Promise.all([
      import("@fontsource/hind-siliguri/400.css"),
      import("@fontsource/hind-siliguri/500.css"),
      import("@fontsource/hind-siliguri/600.css"),
      import("@fontsource/hind-siliguri/700.css"),
    ])
  } catch {
    /* fonts are a progressive enhancement */
  }
}

syncHtmlLang(i18n.language || "en")
ensureBengaliFont(i18n.language || "en")
i18n.on("languageChanged", (lng) => {
  syncHtmlLang(lng)
  ensureBengaliFont(lng)
})

export default i18n
