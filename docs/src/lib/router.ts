import { useEffect, useState } from "react"

/**
 * Tiny client-side router on the History API (no dependency).
 * The route lives in the pathname: `/` (landing), `/changelog` (page).
 * In-page section anchors (`#features`, `#top`, `#main`) stay plain hashes —
 * the pathname decides the page, the hash decides the section.
 *
 * `BASE` auto-adapts to the deploy subpath via Vite's `BASE_URL`
 * (`/` in dev / root, `/Phulcopy` when built with `base: "/Phulcopy/"`).
 */
export const BASE = (import.meta.env.BASE_URL || "/").replace(/\/$/, "")

const ROUTE_EVENT = "app-route"

export function getPath(): string {
  if (typeof window === "undefined") return "/"
  const path = window.location.pathname
  const rel = path.startsWith(BASE) ? path.slice(BASE.length) : path
  return rel === "" ? "/" : rel
}

/** Pending section id to scroll to after a route render (cross-page nav). */
let pendingScroll: string | null = null
export function consumePendingScroll(): string | null {
  const v = pendingScroll
  pendingScroll = null
  return v
}

export function useRoute(): string {
  const [route, setRoute] = useState(getPath)
  useEffect(() => {
    const sync = () => setRoute(getPath())
    // "app-route": fired by navigate() (pushState doesn't emit popstate).
    // "popstate": browser back/forward.
    window.addEventListener(ROUTE_EVENT, sync)
    window.addEventListener("popstate", sync)
    return () => {
      window.removeEventListener(ROUTE_EVENT, sync)
      window.removeEventListener("popstate", sync)
    }
  }, [])
  return route
}

function emit() {
  window.dispatchEvent(new Event(ROUTE_EVENT))
}

/**
 * Navigate client-side. `to` may be a path (`/changelog`) or path+hash
 * (`/#features`) — the hash becomes a pending scroll target resolved by the
 * app once the destination view renders.
 */
export function navigate(to: string) {
  let path = to
  let hash = ""
  const i = to.indexOf("#")
  if (i >= 0) {
    path = to.slice(0, i) || "/"
    hash = to.slice(i + 1)
  }
  if (!path.startsWith("/")) path = "/" + path
  pendingScroll = hash || null
  const url = BASE + (path === "/" ? "/" : path)
  window.history.pushState(null, "", url)
  emit()
}

export function routeHref(path: string): string {
  return BASE + path
}

/** Back button: native history back (restores scroll), fallback to home. */
export function goBack(fallback = "/") {
  if (window.history.length > 1) window.history.back()
  else navigate(fallback)
}
