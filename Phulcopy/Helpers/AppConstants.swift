/*
 AppConstants.swift
 Phulcopy

 Centralized constants for project metadata and configuration
*/

import AppKit

nonisolated enum AppConstants {
	// MARK: - App Information

	static let appName = "Phulcopy"
	static let appTagline = "Healthy clipboard"

	/// Populated from the MARKETING_VERSION build setting
	static let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"

	// MARK: - Author Information

	static let authorName = "Samiur Prapon"
	static let authorWebsite = "prapon.io"

	// MARK: - GitHub Configuration

	static let gitHubOwner = "samiurprapon"
	static let gitHubRepoName = "Phulcopy"

	// MARK: - URLs

	struct URLs {
		/// GitHub API base URL
		static let gitHubAPI = "https://api.github.com"

		/// GitHub repository URL
		static let gitHubRepository = "https://github.com/\(gitHubOwner)/\(gitHubRepoName)"

		/// GitHub latest release URL
		static let gitHubLatestRelease = "https://github.com/\(gitHubOwner)/\(gitHubRepoName)/releases/latest"

		/// GitHub issues URL
		static let gitHubIssues = "https://github.com/\(gitHubOwner)/\(gitHubRepoName)/issues"

		/// Official website URL
		static let website = "https://\(authorWebsite)/Phulcopy/"

		/// GitHub API endpoint for latest release
		static let gitHubLatestReleaseAPI = "\(gitHubAPI)/repos/\(gitHubOwner)/\(gitHubRepoName)/releases/latest"
	}

	// MARK: - Update Configuration

	struct Update {
		/// Size of download buffer chunks (in bytes)
		static let downloadBufferSize = 1024 * 64 // 64KB

		/// False locks the launch check off, overriding any saved preference,
		/// and disables its toggle in Settings.
		static let isLaunchCheckAvailable = false
		static let defaultAutoCheckUpdates = false
	}

	// MARK: - Clipboard Configuration

	struct Clipboard {
		/// Default maximum number of clipboard items to store
		static let defaultStorageLimit = 256

		/// Default maximum number of items to display in UI
		static let defaultDisplayLimit = 64

		/// Maximum storage limit allowed
		static let maxStorageLimit = 1024

		/// Minimum storage limit allowed
		static let minStorageLimit = 1

		/// Polling interval for clipboard changes (in seconds)
		static let pollingInterval: TimeInterval = 0.5

		/// Maximum length of clipboard content to display
		static let maxDisplayLength = 60

		/// Rows rendered initially; more appended as the sentinel row scrolls in
		static let loadChunkSize = 25

		/// Caption format for captured image items (ASCII "x" matches already-persisted items)
		static let imageTitleFormat = "Image %d x %d"
	}

	// MARK: - Storage Configuration

	struct Storage {
		/// Default overall storage cap (MB)
		static let defaultMaxStorageMB = 100

		/// Selectable storage caps (MB), ascending — fine steps at the low end
		/// where the cap is tight, coarser above 1 GB
		static let storageOptionsMB: [Int] = [100, 256, 512, 1024]

		/// Fraction of the cap at which the usage readout switches to a warning tint
		static let warningThreshold: Double = 0.8
	}

	// MARK: - UI Configuration

	struct UI {
		/// Cold default popover size; the live size is user-configurable via
		/// UserDefaults (popoverWidth / popoverHeight).
		static let popoverSize = NSSize(width: 440, height: 520)

		/// Default window width/height on first launch
		static let defaultPopoverWidth = 440
		static let defaultPopoverHeight = 520

		/// Minimum/maximum width selectable in Settings
		static let minPopoverWidth = 320
		static let maxPopoverWidth = 640

		/// Minimum/maximum height selectable in Settings
		static let minPopoverHeight = 360
		static let maxPopoverHeight = 800

		// Font scaling — base of the content + meta text (rows, search, codes).
		static let defaultFontSize = 13
		static let minFontSize = 10
		static let maxFontSize = 24

		/// Family value that means "use the system font" (empty string works too).
		static let systemFontFamily = "System"

		/// Resolved content size. Autoscale derives it from the window W/H ratios
		/// vs the cold defaults; manual mode uses the stored value verbatim.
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

		/// Vertical offset for menu bar icon
		static let menuBarIconVerticalOffset: CGFloat = -1
	}

	// MARK: - Password Generator Configuration

	struct Password {
		/// Minimum password length selectable in the UI
		static let minLength = 8

		/// Maximum password length selectable in the UI
		static let maxLength = 64

		/// Default password length on first launch
		static let defaultLength = 16

		/// Entropy (bits) below this value is considered weak
		static let weakThreshold: Double = 40.0

		/// Entropy (bits) at or above this value is considered strong
		static let strongThreshold: Double = 60.0

		/// Default duration (seconds) the "Password Copied" overlay stays visible
		static let defaultCopiedMessageDuration: Double = 1.0

		/// Minimum duration (seconds) for the copied overlay
		static let minCopiedMessageDuration: Double = 0.5

		/// Maximum duration (seconds) for the copied overlay
		static let maxCopiedMessageDuration: Double = 5.0

		/// Default interval (seconds) for automatic password regeneration
		static let defaultAutoRegenInterval: Double = 30.0

		/// Minimum interval (seconds) for automatic regeneration
		static let minAutoRegenInterval: Double = 10.0

		/// Maximum interval (seconds) for automatic regeneration
		static let maxAutoRegenInterval: Double = 60.0
	}

	// MARK: - TOTP (2FA) Configuration

	struct TOTP {
		/// Code length when a setup key or URI does not specify one
		static let defaultDigits = 6

		/// Code lengths accepted from otpauth:// URIs and the add form
		static let allowedDigits = 6...8

		/// Code lifetime (seconds) when not specified
		static let defaultPeriod = 30

		/// Periods selectable in the add form's advanced options
		static let periodOptions = [30, 60]

		/// Remaining seconds at which the countdown turns to a warning tint
		static let expiryWarningSeconds = 5

		/// Keychain item holding the encoded account list
		static let keychainService = "io.prapon.Phulcopy.totp"
		static let keychainAccount = "accounts"
	}

	// MARK: - Notifications

	struct Notifications {
		/// Posted to ask AppDelegate to dismiss the popover (e.g. after copying a password)
		static let dismissPopover = Notification.Name("io.prapon.Phulcopy.dismissPopover")

		/// Posted by AppDelegate when the popover or shortcut window shows or closes.
		/// userInfo[popoverVisibleUserInfoKey] = Bool,
		/// userInfo[hostWindowUserInfoKey] = HostWindow.
		static let popoverVisibilityChanged = Notification.Name("io.prapon.Phulcopy.popoverVisibilityChanged")
		static let popoverVisibleUserInfoKey = "visible"
		static let hostWindowUserInfoKey = "hostWindow"
		static let pasteAfterSelectionUserInfoKey = "pasteAfterSelection"

		/// Posted after a clipping is selected from a shortcut-opened popover.
		static let pasteToPreviousApplication = Notification.Name("io.prapon.Phulcopy.pasteToPreviousApplication")

		/// Posted when the user-chosen global hot key fires.
		static let globalShortcutPressed = Notification.Name("io.prapon.Phulcopy.globalShortcutPressed")

		/// Posted when the hot key cannot be registered or macOS reserves the
		/// combination. Settings listens and shows a conflict hint.
		static let globalShortcutConflict = Notification.Name("io.prapon.Phulcopy.globalShortcutConflict")

		/// Posted by the Settings shortcut recorder when it gains/loses capture
		/// focus. userInfo[shortcutRecordingUserInfoKey] = Bool. AppDelegate
		/// drops the hot key while recording so the current combination can be
		/// re-recorded without firing it.
		static let shortcutRecordingChanged = Notification.Name("io.prapon.Phulcopy.shortcutRecordingChanged")
		static let shortcutRecordingUserInfoKey = "recording"

		/// Posted when Private Mode is toggled on/off.
		/// userInfo[privateModeUserInfoKey] = Bool.
		static let privateModeChanged = Notification.Name("io.prapon.Phulcopy.privateModeChanged")
		static let privateModeUserInfoKey = "enabled"
	}

	// MARK: - User Defaults Keys

	struct UserDefaultsKeys {
		static let rememberClippings = "rememberClippings"
		static let displayClippings = "displayClippings"
		static let showFullClipboardContent = "showFullClipboardContent"
		static let autoCheckUpdates = "autoCheckUpdates"
		static let privateMode = "privateMode"

		// Storage
		static let maxStorageMB = "maxStorageMB"

		// Password Generator
		static let passwordLength = "passwordLength"
		static let passwordUseLowercase = "passwordUseLowercase"
		static let passwordUseUppercase = "passwordUseUppercase"
		static let passwordUseDigits = "passwordUseDigits"
		static let passwordUseSymbols = "passwordUseSymbols"
		static let passwordExcludeAmbiguous = "passwordExcludeAmbiguous"
		static let copiedMessageDuration = "copiedMessageDuration"
		static let closePopoverAfterCopy = "closePopoverAfterCopy"
		static let passwordMaskedByDefault = "passwordMaskedByDefault"
		static let autoRegenerateEnabled = "autoRegenerateEnabled"
		static let autoRegenerateInterval = "autoRegenerateInterval"

		// Appearance
		static let appearanceMode = "appearanceMode"
		static let accentTheme = "accentTheme"

		// Global shortcut
		static let globalShortcutEnabled = "globalShortcutEnabled"
		static let globalShortcutKeyCode = "globalShortcutKeyCode"
		static let globalShortcutModifiers = "globalShortcutModifiers"
		static let globalShortcutLabel = "globalShortcutLabel"

		// Window size
		static let popoverWidth = "popoverWidth"
		static let popoverHeight = "popoverHeight"

		// Font
		static let fontFamily = "fontFamily"
		static let fontSize = "fontSize"
		static let autoScaleFont = "autoScaleFont"

		// Navigation
		static let selectedMainTab = "selectedMainTab"

		// Authenticator
		static let totpSegment = "totpSegment"
	}
}
