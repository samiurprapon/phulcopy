// import { LanguageSwitcher } from "@/components/LanguageSwitcher"
import { ThemeToggle } from "@/components/ThemeToggle"
import { SITE } from "@/lib/site"

export function Nav() {
  return (
    <header className="sticky top-0 z-50 w-full border-b bg-background/80 backdrop-blur supports-backdrop-filter:bg-background/60">
      <div className="mx-auto flex h-16 max-w-6xl items-center gap-2 px-4 sm:px-6">
        <a href="#top" className="flex items-center gap-2 rounded-md">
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
        </a>

        <div className="ml-auto flex items-center gap-1">
          {/* <LanguageSwitcher /> */}
          <ThemeToggle />
        </div>
      </div>
    </header>
  )
}
