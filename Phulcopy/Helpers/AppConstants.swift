//
//  AppConstants.swift
//  Phulcopy
//
//  Centralized constants for project metadata and configuration
//

import Foundation

enum AppConstants {
	// MARK: - App Information

	static let appName = "Phulcopy"
	static let appBundleIdentifier = "io.prapon.Phulcopy"
	static let appTagline = "Healthy clipboard"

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

		/// GitHub releases page URL
		static let gitHubReleases = "https://github.com/\(gitHubOwner)/\(gitHubRepoName)/releases"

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
		/// Timeout for network requests (in seconds)
		static let networkTimeout: TimeInterval = 30

		/// Size of download buffer chunks (in bytes)
		static let downloadBufferSize = 1024 * 64 // 64KB
	}

	// MARK: - Clipboard Configuration

	struct Clipboard {
		/// Default maximum number of clipboard items to store
		static let defaultStorageLimit = 100

		/// Default maximum number of items to display in UI
		static let defaultDisplayLimit = 50

		/// Maximum storage limit allowed
		static let maxStorageLimit = 1000

		/// Minimum storage limit allowed
		static let minStorageLimit = 1

		/// Polling interval for clipboard changes (in seconds)
		static let pollingInterval: TimeInterval = 0.5

		/// Maximum length of clipboard content to display
		static let maxDisplayLength = 60
	}

	// MARK: - UI Configuration

	struct UI {
		/// Popover size (cold default; live size is user-configurable via UserDefaults)
		static let popoverSize = NSSize(width: 400, height: 500)

		/// Default popover width/height on first launch
		static let defaultPopoverWidth = 400
		static let defaultPopoverHeight = 500

		/// Minimum/maximum popover width selectable in Settings
		static let minPopoverWidth = 320
		static let maxPopoverWidth = 600

		/// Minimum/maximum popover height selectable in Settings
		static let minPopoverHeight = 360
		static let maxPopoverHeight = 800

		// Font scaling — "content + meta" text (rows, search, password readout, timestamps).
		static let defaultFontSize = 13
		static let minFontSize = 10
		static let maxFontSize = 24

		/// Resolved CONTENT size. Autoscale derives it purely from the popover W/H
		/// ratio vs the cold defaults; manual mode uses the stored value verbatim.
		static func contentFontSize(autoScale: Bool, manualSize: Int,
		                            popoverWidth: Int, popoverHeight: Int) -> CGFloat {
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

		/// Meta text (timestamps, index, strength) = content − 2, floored at 8.
		static func metaFontSize(contentSize: CGFloat) -> CGFloat {
			min(max(contentSize - 2, 8), CGFloat(maxFontSize))
		}

		/// Password readout = content + 6, ceiling 28 (≈ today's .title3 at default).
		static func readoutFontSize(contentSize: CGFloat) -> CGFloat {
			min(max(contentSize + 6, 8), 28)
		}

		/// Menu bar icon size
		static let menuBarIconSize: CGFloat = 18

		/// Vertical offset for menu bar icon
		static let menuBarIconVerticalOffset: CGFloat = -1

		/// About tab app icon size
		static let aboutIconSize: CGFloat = 64

		/// About tab icon background size
		static let aboutIconBackgroundSize: CGFloat = 80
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

	// MARK: - Notifications

	struct Notifications {
		/// Posted to ask AppDelegate to dismiss the popover (e.g. after copying a password)
		static let dismissPopover = Notification.Name("io.prapon.Phulcopy.dismissPopover")

		/// Posted by AppDelegate when the popover shows or closes.
		/// userInfo[popoverVisibleUserInfoKey] = Bool.
		static let popoverVisibilityChanged = Notification.Name("io.prapon.Phulcopy.popoverVisibilityChanged")
		static let popoverVisibleUserInfoKey = "visible"

		/// Posted when Private Mode is toggled on/off.
		/// userInfo[privateModeUserInfoKey] = Bool.
		static let privateModeChanged = Notification.Name("io.prapon.Phulcopy.privateModeChanged")
		static let privateModeUserInfoKey = "enabled"
	}

	// MARK: - User Defaults Keys

	struct UserDefaultsKeys {
		static let rememberClippings = "rememberClippings"
		static let displayClippings = "displayClippings"
		static let startAtStartup = "startAtStartup"
		static let autoCheckUpdates = "autoCheckUpdates"
		static let privateMode = "privateMode"

		// Window
		static let popoverWidth = "popoverWidth"
		static let popoverHeight = "popoverHeight"

		// Font
		static let fontSize = "fontSize"
		static let autoScaleFont = "autoScaleFont"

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
	}
}
