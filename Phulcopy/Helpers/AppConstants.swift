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
		/// Minimum interval between update checks (in seconds)
		static let checkInterval: TimeInterval = 3600 // 1 hour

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
		/// Popover size
		static let popoverSize = NSSize(width: 400, height: 500)

		/// Menu bar icon size
		static let menuBarIconSize: CGFloat = 18

		/// Vertical offset for menu bar icon
		static let menuBarIconVerticalOffset: CGFloat = -1

		/// About tab app icon size
		static let aboutIconSize: CGFloat = 64

		/// About tab icon background size
		static let aboutIconBackgroundSize: CGFloat = 80
	}

	// MARK: - Vault Configuration

	struct Vault {
		/// Default auto-lock timer
		static let defaultAutoLockTimer: VaultAutoLockTimer = .fiveMinutes

		/// Maximum length of vault content to display
		static let maxDisplayLength = 60
	}

	// MARK: - User Defaults Keys

	struct UserDefaultsKeys {
		static let rememberClippings = "rememberClippings"
		static let displayClippings = "displayClippings"
		static let startAtStartup = "startAtStartup"
		static let autoCheckUpdates = "autoCheckUpdates"

		// Vault keys
		static let vaultRequireBiometric = "vaultRequireBiometric"
		static let vaultAutoLockTimer = "vaultAutoLockTimer"
	}
}

// MARK: - Vault Auto Lock Timer

enum VaultAutoLockTimer: String, CaseIterable, Codable {
	case thirtySeconds = "30 Seconds"
	case oneMinute = "1 Minute"
	case fiveMinutes = "5 Minutes"
	case never = "Never"

	var timeInterval: TimeInterval {
		switch self {
		case .thirtySeconds: return 30
		case .oneMinute: return 60
		case .fiveMinutes: return 300
		case .never: return .infinity
		}
	}
}
