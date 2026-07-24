import { useEffect, useState } from "react"

import snapshot from "@/data/changelog.json"
import { SITE, type ReleaseEntry } from "@/lib/site"

type GhAsset = { name: string; browser_download_url: string }
type GhRelease = {
  tag_name: string
  name: string | null
  body: string | null
  prerelease: boolean
  published_at: string | null
  html_url: string
  assets: GhAsset[]
}

function mapRelease(r: GhRelease): ReleaseEntry {
  const dmg = r.assets?.find((a) => a.name.endsWith(".dmg"))
  return {
    tag: r.tag_name,
    name: r.name || r.tag_name,
    version: r.tag_name.replace(/^v/, ""),
    date: r.published_at,
    prerelease: r.prerelease,
    htmlUrl: r.html_url,
    dmgUrl: dmg ? dmg.browser_download_url : null,
    body: r.body ?? "",
  }
}

export function useChangelog() {
  const [releases, setReleases] = useState<ReleaseEntry[]>(
    snapshot as ReleaseEntry[]
  )
  const [live, setLive] = useState(false)
  const [loading, setLoading] = useState(true)

  useEffect(() => {
    let cancelled = false

    fetch(SITE.releasesApi, {
      headers: { Accept: "application/vnd.github.v3+json" },
    })
      .then(async (res) => {
        if (!res.ok) throw new Error(`status ${res.status}`)
        const json = (await res.json()) as GhRelease[]
        if (!Array.isArray(json) || json.length === 0) {
          throw new Error("empty")
        }
        if (cancelled) return
        setReleases(json.map(mapRelease))
        setLive(true)
      })
      .catch(() => {
        /* keep the committed snapshot */
      })
      .finally(() => {
        if (!cancelled) setLoading(false)
      })

    return () => {
      cancelled = true
    }
  }, [])

  return { releases, live, loading }
}
