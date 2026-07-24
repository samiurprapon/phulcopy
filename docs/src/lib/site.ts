// Central source of truth for product facts used across the marketing site.
// Values verified against the native app source (AppConstants.swift, project.pbxproj).
export const SITE = {
  name: "Phulcopy",
  nameBn: "ফুলকপি",
  tagline: "Healthy clipboard",
  author: "Samiur Prapon",
  authorUrl: "https://prapon.dev",
  productUrl: "https://prapon.dev/Phulcopy/",
  version: "0.4.9",
  macos: "macOS 14.0",
  repo: "samiurprapon/Phulcopy",
  releasesLatest: "https://github.com/samiurprapon/Phulcopy/releases/latest",
  releasesApi: "https://api.github.com/repos/samiurprapon/Phulcopy/releases",
  releasesPage: "https://github.com/samiurprapon/Phulcopy/releases",
  issuesUrl: "https://github.com/samiurprapon/Phulcopy/issues",
} as const

export type ReleaseEntry = {
  tag: string
  name: string
  version: string
  date: string | null
  prerelease: boolean
  htmlUrl: string
  dmgUrl: string | null
  body: string
}
