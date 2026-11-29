/*
 AppConstants.swift
 Phulcopy

 Centralized constants for project metadata and configuration
*/

import Foundation

enum AppConstants {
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
		/// Width includes the 52pt sidebar rail
		static let popoverSize = NSSize(width: 440, height: 520)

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

		/// Posted by AppDelegate when the popover shows or closes.
		/// userInfo[popoverVisibleUserInfoKey] = Bool.
		static let popoverVisibilityChanged = Notification.Name("io.prapon.Phulcopy.popoverVisibilityChanged")
		static let popoverVisibleUserInfoKey = "visible"
		static let pasteAfterSelectionUserInfoKey = "pasteAfterSelection"

		/// Posted after a clipping is selected from a shortcut-opened popover.
		static let pasteToPreviousApplication = Notification.Name("io.prapon.Phulcopy.pasteToPreviousApplication")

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
		static let startAtStartup = "startAtStartup"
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

		// Navigation
		static let selectedMainTab = "selectedMainTab"

		// Authenticator
		static let totpSegment = "totpSegment"
	}
}
