/*
 AppConstants.swift
 Phulcopy

 Centralized constants for project metadata and configuration
*/

import AppKit

nonisolated enum AppConstants {
  // MARK: - App Information

  // "Phulkopi" is Bengali for cauliflower. Swap the ending for "copy" and you get a clipboard manager.
  static let appName = "Phulcopy"
  static let appTagline = "Healthy clipboard"

  /// Comes from the `MARKETING_VERSION` build setting.
  static let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"

  // MARK: - Author Information

  static let authorName = "Samiur Prapon"
  static let authorWebsite = "prapon.io"

  // MARK: - GitHub Configuration

  static let gitHubOwner = "samiurprapon"
  static let gitHubRepoName = "Phulcopy"

  // MARK: - URLs

  struct URLs {
    static let gitHubAPI = "https://api.github.com"
    static let gitHubRepository = "https://github.com/\(gitHubOwner)/\(gitHubRepoName)"
    static let gitHubLatestRelease = "https://github.com/\(gitHubOwner)/\(gitHubRepoName)/releases/latest"
    static let gitHubIssues = "https://github.com/\(gitHubOwner)/\(gitHubRepoName)/issues"
    static let website = "https://\(authorWebsite)/Phulcopy/"
    static let gitHubLatestReleaseAPI = "\(gitHubAPI)/repos/\(gitHubOwner)/\(gitHubRepoName)/releases/latest"
  }

  // MARK: - Update Configuration

  struct Update {
    static let downloadBufferSize = 1024 * 64

    // TODO: Turn this on once the repository is public; the API returns 404 until then.
    /// `false` overrides any saved preference and disables the toggle in Settings.
    static let isLaunchCheckAvailable = false
    static let defaultAutoCheckUpdates = false
  }

  // MARK: - Clipboard Configuration

  struct Clipboard {
    static let defaultStorageLimit = 256
    static let defaultDisplayLimit = 64
    static let maxStorageLimit = 1024
    static let minStorageLimit = 1
    // macOS never announces a copy, so the app keeps asking "anything new?", like a kid
    // in the back seat.
    static let pollingInterval: TimeInterval = 0.5
    static let backgroundDigestBytes = 256 * 1024
    static let maxDisplayLength = 60

    /// Rows rendered at first; the list adds this many each time its end scrolls into view.
    static let loadChunkSize = 25

    /// Keep the ASCII "x": saved items already use it.
    static let imageTitleFormat = "Image %d x %d"
  }

  // MARK: - Storage Configuration

  struct Storage {
    static let defaultMaxStorageMB = 100
    static let storageOptionsMB: [Int] = [100, 256, 512, 1024]

    /// Fraction of the cap at which the usage readout turns to a warning tint.
    static let warningThreshold: Double = 0.8
  }

  // MARK: - UI Configuration

  struct UI {
    static let defaultPopoverWidth = 440
    static let defaultPopoverHeight = 520
    static let minPopoverWidth = 320
    static let maxPopoverWidth = 640
    static let minPopoverHeight = 360
    static let maxPopoverHeight = 800

    static let defaultFontSize = 13
    static let minFontSize = 10
    static let maxFontSize = 24

    /// Family value that means "use the system font" (empty string works too).
    static let systemFontFamily = "System"

    /// Auto-scale follows the window size relative to its default; manual mode uses
    /// `manualSize`. Both are clamped to the font size limits.
    static func contentFontSize(
      autoScale: Bool,
      manualSize: Int,
      popoverWidth: Int,
      popoverHeight: Int
    ) -> CGFloat {
      let base: CGFloat
      if autoScale {
        let widthRatio = CGFloat(popoverWidth) / CGFloat(defaultPopoverWidth)
        let heightRatio = CGFloat(popoverHeight) / CGFloat(defaultPopoverHeight)
        base = CGFloat(defaultFontSize) * (widthRatio + heightRatio) / 2
      } else {
        base = CGFloat(manualSize)
      }
      return min(max(base, CGFloat(minFontSize)), CGFloat(maxFontSize))
    }

    static let menuBarIconSize: CGFloat = 18
    static let menuIconOffset: CGFloat = -1
  }

  // MARK: - Password Generator Configuration

  struct Password {
    static let minLength = 8
    static let maxLength = 64
    static let defaultLength = 16

    // Entropy in bits: weak below the first, strong from the second.
    static let weakThreshold: Double = 40.0
    static let strongThreshold: Double = 60.0

    // Durations and intervals in seconds.
    static let defaultNoticeDuration: Double = 1.0
    static let minNoticeDuration: Double = 0.5
    static let maxNoticeDuration: Double = 5.0
    static let defaultAutoRegenInterval: Double = 30.0
    static let minAutoRegenInterval: Double = 10.0
    static let maxAutoRegenInterval: Double = 60.0
  }

  // MARK: - TOTP (2FA) Configuration

  struct TOTP {
    // Used when the setup key or URI doesn't specify them. Period in seconds.
    static let defaultDigits = 6
    static let defaultPeriod = 30

    static let allowedDigits = 6...8
    static let periodOptions = [30, 60]

    /// Remaining seconds at which the countdown turns to a warning tint.
    static let expiryWarningSeconds = 5

    static let keychainService = "io.prapon.Phulcopy.totp"
    static let keychainAccount = "accounts"
  }

  // MARK: - Notifications

  struct Notifications {
    static let dismissPopover = Notification.Name("io.prapon.Phulcopy.dismissPopover")

    /// Posted when the popover or shortcut window shows or closes.
    /// `userInfo[visibilityKey]` = `Bool`,
    /// `userInfo[hostKey]` = `HostWindow`,
    /// `userInfo[pasteOnSelectKey]` = `Bool`.
    static let popoverVisibilityChanged = Notification.Name("io.prapon.Phulcopy.popoverVisibilityChanged")

    /// Posted just before the popover or shortcut window shows, so its first frame is
    /// up to date. `userInfo[hostKey]` = `HostWindow`.
    static let hostWillShow = Notification.Name("io.prapon.Phulcopy.hostWillShow")
    static let visibilityKey = "visible"
    static let hostKey = "hostWindow"
    static let pasteOnSelectKey = "pasteAfterSelection"

    /// Posted after a clipping is selected from a shortcut-opened popover.
    static let pasteToPreviousApplication = Notification.Name("io.prapon.Phulcopy.pasteToPreviousApplication")

    static let globalShortcutPressed = Notification.Name("io.prapon.Phulcopy.globalShortcutPressed")

    /// Posted when the hot key can't be registered or macOS reserves the combination.
    static let globalShortcutConflict = Notification.Name("io.prapon.Phulcopy.globalShortcutConflict")

    /// `userInfo[recordingKey]` = `Bool`. `AppDelegate` drops the hot key
    /// while recording, so the current combination can be recorded without firing.
    static let shortcutRecordingChanged = Notification.Name("io.prapon.Phulcopy.shortcutRecordingChanged")
    static let recordingKey = "recording"

    /// `userInfo[privateModeKey]` = `Bool`.
    static let privateModeChanged = Notification.Name("io.prapon.Phulcopy.privateModeChanged")
    static let privateModeKey = "enabled"
  }

  // MARK: - User Defaults Keys

  struct UserDefaultsKeys {
    static let rememberClippings = "rememberClippings"
    static let displayClippings = "displayClippings"
    static let showFullClipboardContent = "showFullClipboardContent"
    static let autoCheckUpdates = "autoCheckUpdates"
    static let privateMode = "privateMode"
    static let privateCopyCount = "privatePasteboardCount"

    static let maxStorageMB = "maxStorageMB"

    static let passwordLength = "passwordLength"
    static let passwordUseLowercase = "passwordUseLowercase"
    static let passwordUseUppercase = "passwordUseUppercase"
    static let passwordUseDigits = "passwordUseDigits"
    static let passwordUseSymbols = "passwordUseSymbols"
    static let passwordExcludeAmbiguous = "passwordExcludeAmbiguous"
    static let copyNoticeDuration = "copiedMessageDuration"
    static let closeAfterCopy = "closePopoverAfterCopy"
    static let maskByDefault = "passwordMaskedByDefault"
    static let autoRegenEnabled = "autoRegenerateEnabled"
    static let autoRegenInterval = "autoRegenerateInterval"

    static let appearanceMode = "appearanceMode"
    static let accentTheme = "accentTheme"

    static let globalShortcutEnabled = "globalShortcutEnabled"
    static let globalShortcutKeyCode = "globalShortcutKeyCode"
    static let globalShortcutModifiers = "globalShortcutModifiers"
    static let globalShortcutLabel = "globalShortcutLabel"

    static let popoverWidth = "popoverWidth"
    static let popoverHeight = "popoverHeight"

    static let fontFamily = "fontFamily"
    static let fontSize = "fontSize"
    static let autoScaleFont = "autoScaleFont"

    static let selectedMainTab = "selectedMainTab"

    static let totpSegment = "totpSegment"
  }
}
