# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Phulcopy is a macOS clipboard manager with a favorites system and an integrated password generator. It's a menu bar app built with SwiftUI that runs as an LSUIElement (no dock icon).

**Key characteristics:**

- Menu bar app using NSPopover for the main interface
- macOS-only (deployment target: macOS 14.0+)
- Uses AppKit for menu bar integration, SwiftUI for views
- Swift 6.0 language version

## Build Commands

### Building and Running

```bash
# Open in Xcode
open Phulcopy.xcodeproj

# Then use Xcode: Cmd+R to build and run
# Or Cmd+B to build only
```

### Creating a DMG Distributable

```bash
# Install create-dmg tool first
npm install -g create-dmg

# Build the .app in Xcode (Cmd+B), then:
npx create-dmg ./Phulcopy.app ./
```

### Xcode Project Notes

- **Development Team**: 8YY22VV6C4
- **Bundle Identifier**: io.prapon.Phulcopy
- **Marketing Version**: 0.9.1 (update in project settings when releasing)
- **Code Signing**: Automatic (Debug: "-", Release: "Apple Development")
- **Entitlements**: `Phulcopy.entitlements` (Debug), `PhulcopyRelease.entitlements` (Release)
  - Release enables hardened runtime
  - Both enable app sandbox with JIT, unsigned executable memory, and library validation exceptions

## Architecture

### Pattern: MVVM with Service Layer

```txt
Models/          -> Data structures (ClipboardItem, GitHubRelease, PasswordOptions)
Services/        -> Singletons managing state and business logic
Views/           -> SwiftUI views presenting data
Helpers/         -> Constants and configuration
```

### Core Services

1. **ClipboardManager** - `@Observable`. Owns the lists: item deduplication, favorites system, generated-password capture, and saving. Persists through `ClipboardHistoryStore` (JSON files); inert under unit tests. Exposes `clipboardItems` (newest-first history) and `favoriteItems`. Views talk only to the manager; it coordinates these helpers:
   - **PasteboardMonitor** - Polling (0.5s interval), `changeCount` baseline, pausing for Private Mode, display sleep and user switching.
   - **PasteboardReader** / **PasteboardWriter** - Reads a copy as files, image or text (`nil` if marked sensitive); writes items back. Every write must be passed to `PasteboardMonitor.markSeen(_:)`, or the app captures its own copy.
   - **ThumbnailStore** - `@Observable`. Thumbnails decoded off the main thread, and file icons.
   - **StorageMeter** - Storage breakdown, and which items to evict over the cap.

2. **PasswordGeneratorService** - Builds passwords from length/character-set options; copies the result and saves it to Favorites via ClipboardManager.

3. **TOTPStore** - `@Observable`. 2FA accounts (RFC 6238 TOTP). Whole account list stored as one JSON blob in a Keychain generic-password item (`io.prapon.Phulcopy.totp`), loaded lazily on first 2FA tab open. Codes come from stateless `TOTPGenerator` (CryptoKit HMAC); setup input parsed by `TOTPAccount.parse` (Base32 key or `otpauth://totp` URI).

4. **UpdateService** - `@Observable`. GitHub API integration for update checking.

> **Reactivity note:** `ClipboardManager`, `TOTPStore` and `UpdateService` use the `@Observable` macro and are injected via `.environment(...)` / read via `@Environment(ClipboardManager.self)`.

### Entry Points

- **PhulcopyApp.swift** - SwiftUI App entry point, injects services as environment objects
- **AppDelegate.swift** - NSApplicationDelegate, sets up menu bar NSStatusItem and NSPopover

### Main View Structure

**MainView** - Left icon sidebar rail (52pt) + content column, plus a settings overlay. Rail groups tabs via `MainTab.group`: History (Clipboard, Favorites) | Security (Generate, Authenticator); Preferences and Quit sit at the rail bottom. Content header shows tab title, count subtitle, tab actions (Clear / Add) and the Private Mode toggle. Selected tab persists in `selectedMainTab`.

- **Clipboard tab** - History of copied items with a shared fuzzy search bar
- **Generate tab** - Password generator (no search bar shown here)
- **Favorites tab** - Starred items + generated passwords, same fuzzy search bar
- **Authenticator tab** - Live TOTP codes with countdown; click copies via `ClipboardManager.copyOneTimeCode` (not recorded in history, marked concealed). Inner segments Localhost / Others split by `TOTPAccount.isLocalhost` (auto-detected from issuer/account at add time, movable via context menu; last segment in `totpSegment`). Each account holds optional `backupCodes` (click copies + marks used). Text-based add form opened from the header Add button
- **Settings** - Full-view overlay (cross-fade) toggled from the rail gear. Same rail + `PaneHeader` layout: Back on top, panes General, Clipboard | Passwords | Updates, About. Shared rail pieces live in `Views/SidebarComponents.swift`

Searchable tabs (all but Generate) rank results by fuzzy-match relevance (best match first) when a query is active, and fall back to newest-first order when the query is empty. Clipboard and Favorites searches run off the main thread and `MainView` keeps the ranked ids; the previous results stay on screen until the next search finishes. See `Phulcopy/Helpers/FuzzySearch.swift`.

### Data Persistence Strategy

| Data | Storage Method |
| ------ | ---------------- |
| Clipboard items | JSON file (`Application Support/Phulcopy/History`) |
| Favorites (incl. generated passwords) | JSON file (`Application Support/Phulcopy/History`) |
| Settings | UserDefaults with `@AppStorage` |
| 2FA accounts (incl. secrets) | Keychain (single generic-password item) |

All data stored locally; no cloud sync, no database.

### Important macOS Integration Notes

1. **LSUIElement = YES** - App runs without dock icon, purely menu bar based
2. **NSStatusItem** - Menu bar icon with popover presentation
3. **NSPopover** - Main UI presented as detached popover
4. **App Sandbox** - Enabled with network client entitlement for update checking
5. **Hardened Runtime** - Enabled for release builds

### Theming

`Helpers/Theme.swift` holds all design tokens — use them instead of raw colors:

- **Accent**: `AccentTheme` presets (default **Leaf** green, from the cauliflower logo). Applied at each hosting root via `.themedRoot()` (sets `.tint` + `\.themeAccent` env). Read `@Environment(\.themeAccent)` where a `Color` is needed; don't use `Color.accentColor` (macOS lets the user's system accent override the asset accent).
- **Surfaces**: `Theme.contentBackground`, `cardBackground`/`cardStroke` (via `.themedCard()`), `inputBackground`, `hoverFill`, `rowFill(accent:isActive:isHovered:)`.
- **Semantic**: `Theme.success` / `warning` / `danger` / `favorite`. **Radii**: `Theme.Radius.small…xLarge`.
- **Appearance**: `AppearanceMode` (System/Light/Dark) applied to `NSApp.appearance` by `AppDelegate`.

### Configuration Centralization

`AppConstants.swift` contains all magic numbers, URLs, and configuration:

- Clipboard polling interval, storage/display limits
- UI dimensions (popover size, icon sizes)
- GitHub URLs and API endpoints
- Password generator options (length, entropy thresholds, copied-overlay timing)

### UserDefaults Keys

Defined in `AppConstants.UserDefaultsKeys`:

- Clipboard: `rememberClippings`, `displayClippings`, `privateMode`
- Startup/updates: `autoCheckUpdates` (default off; locked off by `AppConstants.Update.isLaunchCheckAvailable`) (Launch at Login state is owned by macOS via `SMAppService`)
- Appearance: `appearanceMode`, `accentTheme`
- Navigation/Authenticator: `selectedMainTab`, `totpSegment`
- Password generator: `passwordLength`, `passwordUseLowercase`/`Uppercase`/`Digits`/`Symbols`, `passwordExcludeAmbiguous`, `passwordMaskedByDefault`, `copiedMessageDuration`, `closePopoverAfterCopy`, `autoRegenerateEnabled`, `autoRegenerateInterval`
- Global shortcut: `globalShortcutEnabled`, `globalShortcutKeyCode`, `globalShortcutModifiers`, `globalShortcutLabel` (Carbon hot key owned by `GlobalShortcutManager`; re-registers live on change)
- Window/font customization: `popoverWidth`, `popoverHeight`, `fontFamily`, `fontSize`, `autoScaleFont` (window applies to both popover and shortcut window; fonts resolve via `AppFont.appFont(role:)`)

### Code Conventions

- Services use the `@Observable` macro (Swift Observation); views observe via `@Environment(ClipboardManager.self)`.
- New `.swift` files under `Phulcopy/` are auto-included by the folder-synced Xcode group (`PBXFileSystemSynchronizedRootGroup`) — no `project.pbxproj` edit needed.
- Error types conform to `LocalizedError` with user-friendly descriptions
- Async/await used for network calls
- Swift 6 language mode. App target default isolation is `MainActor` (the test target has none): mark pure or background code `nonisolated`, and async work that must leave the main thread `@concurrent`

### Comment Conventions

**File headers** — keep each file's existing header as-is; no copyright lines. New files use a `/* */` header block naming the file, project, and a one-line purpose (pattern: `AppConstants.swift`).

- Explanatory comments spanning 3+ lines use `/* … */` block comments; one-liners use `//`. `///` remains for doc comments; `// MARK:` always stays a line comment.
- `///` doc comments: public API + non-obvious logic only. State contracts, invariants, side effects, threading — never restate the member name.
- Inline `//`: why, not what — rationale, invariants, gotchas, perf/threading notes. No narration of the next line.
- `// MARK: - Title Case` to section files over ~150 lines.
- No commented-out code — delete it; git remembers. No TODO/FIXME without an owner.
- English only; identifiers in backticks.
