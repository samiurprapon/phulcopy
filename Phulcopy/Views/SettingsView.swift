/*
 SettingsView.swift
 Phulcopy

 Created by Samiur Prapon on 31/5/25.
*/

import Foundation
import SwiftUI

struct SettingsView: View {
	@Binding var showingSettings: Bool
	@EnvironmentObject var updateService: UpdateService
	@Environment(ClipboardManager.self) private var clipboardManager

	// General tab storage
	@AppStorage(AppConstants.UserDefaultsKeys.rememberClippings) private var rememberClippings: Int = AppConstants.Clipboard.defaultStorageLimit
	@AppStorage(AppConstants.UserDefaultsKeys.displayClippings) private var displayClippings: Int = AppConstants.Clipboard.defaultDisplayLimit
	@AppStorage(AppConstants.UserDefaultsKeys.maxStorageMB) private var maxStorageMB: Int = AppConstants.Storage.defaultMaxStorageMB
	@AppStorage(AppConstants.UserDefaultsKeys.startAtStartup) private var startAtStartup: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.autoCheckUpdates) private var autoCheckUpdates: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.globalShortcutEnabled) private var globalShortcutEnabled: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.globalShortcutKeyCode) private var shortcutKeyCode: Int = GlobalShortcutManager.defaultKeyCode
	@AppStorage(AppConstants.UserDefaultsKeys.globalShortcutModifiers) private var shortcutModifiers: Int = GlobalShortcutManager.defaultModifiers
	@AppStorage(AppConstants.UserDefaultsKeys.globalShortcutLabel) private var shortcutLabel: String = GlobalShortcutManager.defaultLabel
	@AppStorage(AppConstants.UserDefaultsKeys.focusSearchOnOpen) private var focusSearchOnOpen: Bool = true
	@State private var isShortcutRecording = false
	@State private var shortcutConflict = false
	@AppStorage(AppConstants.UserDefaultsKeys.showFullClipboardContent) private var showFullContent: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.copiedMessageDuration) private var copiedMessageDuration: Double = AppConstants.Password.defaultCopiedMessageDuration
	@AppStorage(AppConstants.UserDefaultsKeys.closePopoverAfterCopy) private var closePopoverAfterCopy: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.passwordMaskedByDefault) private var passwordMaskedByDefault: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.autoRegenerateEnabled) private var autoRegenerateEnabled: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.autoRegenerateInterval) private var autoRegenerateInterval: Double = AppConstants.Password.defaultAutoRegenInterval

	@State private var selectedTab = 0
	@State private var showUpdateAlert = false
	@State private var breakdown = ClipboardManager.StorageBreakdown(
		imagesBytes: 0, filesBytes: 0, textBytes: 0, favoritesBytes: 0
	)

	var body: some View {
		VStack(spacing: 0) {
			// Header with back button
			HStack {
				Button(action: {
					showingSettings = false
				}) {
					HStack(spacing: 4) {
						Image(systemName: "chevron.left")
							.font(.system(size: 14, weight: .medium))
						Text("Back")
							.font(.system(size: 14, weight: .medium))
					}
				}
				.buttonStyle(.borderless)
				.help("Back to clipboard")

				Spacer()
			}
			.padding(.horizontal, 16)
			.padding(.vertical, 12)
			.background(Color(NSColor.controlBackgroundColor))
			// Title centered over the whole bar, clear of the Back button.
			.overlay {
				Text("Settings")
					.font(.headline)
					.allowsHitTesting(false)
			}

			// Modern tab picker
			VStack(spacing: 0) {
				Picker("", selection: $selectedTab) {
					Text("General").tag(0)
					Text("Updates").tag(1)
					Text("About").tag(2)
				}
				.pickerStyle(.segmented)
				.padding(.horizontal, 16)
				.padding(.vertical, 8)

				Divider()
			}

			// Content area with proper spacing
			ScrollView {
				Group {
					switch selectedTab {
					case 0:
						generalTab
					case 1:
						updatesTab
					case 2:
						aboutTab
					default:
						EmptyView()
					}
				}
				.padding(20)
			}
			.background(Color(NSColor.windowBackgroundColor))
		}
		.onAppear {
			clampDisplayToRemember()
			refreshStorageUsage()
		}
		.onChange(of: rememberClippings) {
			clampDisplayToRemember()
		}
		.onChange(of: clipboardManager.clipboardItems) {
			refreshStorageUsage()
		}
		.onChange(of: clipboardManager.favoriteItems) {
			refreshStorageUsage()
		}
		.onChange(of: maxStorageMB) {
			clipboardManager.applyStorageLimit()
			refreshStorageUsage()
		}
	}

	// MARK: - State & Storage Helpers

	private func refreshStorageUsage() {
		breakdown = clipboardManager.storageBreakdown()
	}

	/// Keeps Remember ≥ Display: storage is trimmed to Remember, so a Display
	/// above it would have no visible effect. Also repairs legacy stored values.
	private func clampDisplayToRemember() {
		if displayClippings > rememberClippings {
			displayClippings = rememberClippings
		}
	}

	private var storageCapBytes: Int64 {
		Int64(maxStorageMB) * 1_000_000
	}

	private static func byteText(_ mb: Int) -> String {
		ByteCountFormatter.string(fromByteCount: Int64(mb) * 1_000_000, countStyle: .file)
	}

	private var usedFraction: Double {
		guard storageCapBytes > 0 else { return 0 }
		return Double(breakdown.usedBytes) / Double(storageCapBytes)
	}

	private var isOverCap: Bool {
		breakdown.usedBytes > storageCapBytes
	}

	private var usageTint: Color {
		if isOverCap { return .red }
		if usedFraction >= AppConstants.Storage.warningThreshold { return .orange }
		return .primary
	}

	private var usedPercentText: String {
		"\(Int((usedFraction * 100).rounded()))%"
	}

	// MARK: - Tabs

	private var generalTab: some View {
		VStack(alignment: .leading, spacing: 24) {
			VStack(alignment: .leading, spacing: 16) {
				Text("Clipboard Settings")
					.font(.headline)
					.foregroundColor(.primary)

				VStack(spacing: 12) {
					settingRow(
						title: "Remember",
						subtitle: "Number of clipboard items to store",
						content:
							Stepper(value: $rememberClippings, in: AppConstants.Clipboard.minStorageLimit...AppConstants.Clipboard.maxStorageLimit) {
								Text("\(rememberClippings)")
									.monospacedDigit()
									.frame(width: 56, alignment: .trailing)
							}
					)

					settingRow(
						title: "Display",
						subtitle: "Number of items shown in the menu (at most Remember)",
						content:
							Stepper(value: $displayClippings, in: AppConstants.Clipboard.minStorageLimit...rememberClippings) {
								Text("\(displayClippings)")
									.monospacedDigit()
									.frame(width: 56, alignment: .trailing)
							}
					)

					settingRow(
						title: "Show Full Content",
						subtitle: "Show entire text instead of truncating",
						content:
							Toggle("", isOn: $showFullContent)
								.toggleStyle(.switch)
					)
				}
			}

			Divider()

			VStack(alignment: .leading, spacing: 16) {
				Text("Storage")
					.font(.headline)
					.foregroundColor(.primary)

				VStack(alignment: .leading, spacing: 12) {
					HStack(alignment: .firstTextBaseline) {
						VStack(alignment: .leading, spacing: 2) {
							Text("Usage")
								.font(.body)
								.foregroundColor(.primary)
							Text("Space used by clipboard history, favorites and images")
								.font(.footnote)
								.foregroundColor(.secondary)
						}

						Spacer()

						VStack(alignment: .trailing, spacing: 2) {
							Text(usedPercentText)
								.font(.body.weight(.semibold))
								.monospacedDigit()
								.foregroundColor(usageTint)
								.contentTransition(.numericText())
							Text("\(ByteCountFormatter.string(fromByteCount: breakdown.usedBytes, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: storageCapBytes, countStyle: .file))")
								.font(.caption)
								.monospacedDigit()
								.foregroundColor(.secondary)
						}
						.animation(.easeInOut(duration: 0.25), value: breakdown)
					}

					StorageBreakdownBar(breakdown: breakdown, capBytes: storageCapBytes)

					Divider()

					HStack(alignment: .firstTextBaseline) {
						VStack(alignment: .leading, spacing: 2) {
							Text("Storage Limit")
								.font(.body)
								.foregroundColor(.primary)
							Text("Maximum space used by clipboard history, favorites and images")
								.font(.footnote)
								.foregroundColor(.secondary)
						}

						Spacer()

						Picker("Storage Limit", selection: $maxStorageMB) {
							ForEach(AppConstants.Storage.storageOptionsMB, id: \.self) { mb in
								Text(Self.byteText(mb))
									.tag(mb)
							}
						}
						.pickerStyle(.menu)
						.labelsHidden()
						.frame(minWidth: 100)
					}
				}
				.padding(.vertical, 8)
				.padding(.horizontal, 12)
				.background(
					RoundedRectangle(cornerRadius: 8)
						.fill(Color(NSColor.controlBackgroundColor).opacity(0.5))
				)
			}

			Divider()

			VStack(alignment: .leading, spacing: 16) {
				Text("Privacy")
					.font(.headline)
					.foregroundColor(.primary)

				settingRow(
					title: "Private Mode",
					subtitle: "Stop capturing new clipboard copies until turned off",
					content:
						Toggle("", isOn: $privateMode)
							.toggleStyle(.switch)
				)
			}

			Divider()

			VStack(alignment: .leading, spacing: 16) {
				Text("System")
					.font(.headline)
					.foregroundColor(.primary)

				settingRow(
					title: "Launch at Login",
					subtitle: "Start Phulcopy automatically when you log in",
					content:
						Toggle("", isOn: $startAtStartup)
							.toggleStyle(.switch)
				)
			}

			Divider()

			VStack(alignment: .leading, spacing: 16) {
				Text("HotKey")
					.font(.headline)
					.foregroundColor(.primary)

				// Merged card: toggle + subtitle up top, recorder + reset
				// beneath — same card visual as settingRow, built inline
				// because its title-left/content-right split doesn't fit.
				VStack(alignment: .leading, spacing: 12) {
					HStack(alignment: .center, spacing: 16) {
						VStack(alignment: .leading, spacing: 2) {
							Text("Enable HotKey")
								.font(.body)
								.foregroundColor(.primary)
							Text("Open Phulcopy anywhere with \(shortcutLabel)")
								.font(.footnote)
								.foregroundColor(.secondary)
						}
						.frame(maxWidth: .infinity, alignment: .leading)

						Toggle("", isOn: $globalShortcutEnabled)
							.toggleStyle(.switch)
					}

					HStack(spacing: 8) {
						ShortcutRecorderField(
							label: shortcutLabel,
							isRecording: $isShortcutRecording
						) { keyCode, modifiers, label in
							shortcutConflict = false
							shortcutKeyCode = keyCode
							shortcutModifiers = modifiers
							shortcutLabel = label
						}

						Button {
							shortcutConflict = false
							shortcutKeyCode = GlobalShortcutManager.defaultKeyCode
							shortcutModifiers = GlobalShortcutManager.defaultModifiers
							shortcutLabel = GlobalShortcutManager.defaultLabel
						} label: {
							HStack(spacing: 4) {
								Image(systemName: "arrow.counterclockwise")
								Text("Reset")
							}
							.font(.callout)
						}
						.buttonStyle(.borderless)
						.help("Reset to \(GlobalShortcutManager.defaultLabel)")

						Spacer()
					}
					.disabled(!globalShortcutEnabled)
				}
				.padding(.vertical, 8)
				.padding(.horizontal, 12)
				.background(
					RoundedRectangle(cornerRadius: 8)
						.fill(Color(NSColor.controlBackgroundColor).opacity(0.5))
				)

				if shortcutConflict {
					Label("Already in use by another app. Pick a different shortcut.", systemImage: "exclamationmark.triangle.fill")
						.font(.footnote)
						.foregroundColor(.orange)
						.padding(.horizontal, 12)
				}

				settingRow(
					title: "Focus Search on Open",
					subtitle: "Put the cursor in the search field when the popover opens",
					content:
						Toggle("", isOn: $focusSearchOnOpen)
							.toggleStyle(.switch)
				)
			}
			.onReceive(NotificationCenter.default.publisher(for: AppConstants.Notifications.globalShortcutConflict)) { _ in
				shortcutConflict = true
			}

			Divider()

			VStack(alignment: .leading, spacing: 16) {
				Text("Password Generator")
					.font(.headline)
					.foregroundColor(.primary)

				VStack(spacing: 12) {
					settingRow(
						title: "Copied Message",
						subtitle: "How long the 'Password Copied' message stays on screen",
						content:
							Stepper(value: $copiedMessageDuration, in: AppConstants.Password.minCopiedMessageDuration...AppConstants.Password.maxCopiedMessageDuration, step: 0.5) {
								Text("\(copiedMessageDuration, specifier: "%.1f") s")
									.monospacedDigit()
									.frame(width: 56, alignment: .trailing)
							}
					)

					settingRow(
						title: "Close on Copy",
						subtitle: "Dismiss the popover automatically after copying a password",
						content:
							Toggle("", isOn: $closePopoverAfterCopy)
								.toggleStyle(.switch)
					)

					settingRow(
						title: "Mask by Default",
						subtitle: "Show passwords as first 3 + ••• + last 3 by default",
						content:
							Toggle("", isOn: $passwordMaskedByDefault)
								.toggleStyle(.switch)
					)

					settingRow(
						title: "Auto-Regenerate",
						subtitle: "Automatically generate a new password on a timer",
						content:
							Toggle("", isOn: $autoRegenerateEnabled)
								.toggleStyle(.switch)
					)

					settingRow(
						title: "Interval",
						subtitle: "Seconds between automatic regenerations",
						content:
							Stepper(value: $autoRegenerateInterval, in: AppConstants.Password.minAutoRegenInterval...AppConstants.Password.maxAutoRegenInterval, step: 1.0) {
								Text("\(autoRegenerateInterval, specifier: "%.0f") s")
									.monospacedDigit()
									.frame(width: 56, alignment: .trailing)
							}
					)
				}
			}

			Spacer(minLength: 20)
		}
	}

	private var updatesTab: some View {
		VStack(alignment: .leading, spacing: 24) {
			VStack(alignment: .leading, spacing: 16) {
				Text("Update Settings")
					.font(.headline)
					.foregroundColor(.primary)

				settingRow(
					title: "Automatic Updates",
					subtitle: "Check for updates automatically on startup",
					content:
						Toggle("", isOn: $autoCheckUpdates)
							.toggleStyle(.switch)
				)
			}

			Divider()

			VStack(alignment: .leading, spacing: 16) {
				Text("Check for Updates")
					.font(.headline)
					.foregroundColor(.primary)

				VStack(alignment: .leading, spacing: 12) {
					Text("Current Version: \(AppConstants.appVersion)")
						.font(.subheadline)
						.foregroundColor(.secondary)

					Button(action: checkForUpdates) {
						HStack {
							if updateService.isCheckingForUpdates {
								ProgressView()
									.scaleEffect(0.8)
									.frame(width: 16, height: 16)
							} else {
								Image(systemName: "arrow.clockwise")
							}
							Text(updateService.isCheckingForUpdates ? "Checking..." : "Check for Updates")
						}
						.frame(maxWidth: .infinity)
					}
					.buttonStyle(.borderedProminent)
					.disabled(updateService.isCheckingForUpdates)

					if !updateService.updateStatusMessage.isEmpty {
						Text(updateService.updateStatusMessage)
							.font(.caption)
							.foregroundColor(updateService.updateAvailable ? .green : .secondary)
							.padding(.top, 4)
					}

					// Download progress view (indeterminate — no granular progress
					// from the one-shot download API)
					if updateService.isDownloadingUpdate {
						VStack(spacing: 8) {
							Text("Downloading...")
								.font(.caption)
								.foregroundColor(.secondary)

							ProgressView()
								.progressViewStyle(.linear)
						}
						.padding(.top, 8)
					}
				}
				.padding(.vertical, 8)
			}

			Spacer(minLength: 20)
		}
		.alert("Update Available", isPresented: $showUpdateAlert) {
			Button("Download and Install") {
				Task {
					await updateService.downloadAndInstallUpdate()
				}
			}
			Button("Open in Browser") {
				updateService.openReleasePage()
			}
			Button("Later") {}
		} message: {
			Text("A new version \(updateService.latestRelease?.version ?? "") is available!")
		}
	}

	private var aboutTab: some View {
		VStack(alignment: .leading, spacing: 24) {
			HStack(alignment: .top, spacing: 20) {
                Image("Phulcopy")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
					.frame(width: 64, height: 64)
					.foregroundStyle(Color(NSColor.windowBackgroundColor))
					.cornerRadius(12)
					.background(
						RoundedRectangle(cornerRadius: 12)
							.fill(Color.blue.opacity(0.1))
							.frame(width: 80, height: 80)
					)

				VStack(alignment: .leading, spacing: 4) {
					Text(AppConstants.appName)
						.font(.largeTitle)
						.fontWeight(.bold)
						.foregroundColor(.primary)

					Text(AppConstants.appTagline)
						.font(.body)
						.foregroundColor(.secondary)
						.fixedSize(horizontal: false, vertical: true)

                    Text("Version \(AppConstants.appVersion)")
                        .font(.subheadline)
                        .foregroundColor(.primary)
                        .padding(.top, 4)

					Text("© \(String(Calendar.current.component(.year, from: Date()))) \(AppConstants.authorName)")
						.font(.footnote)
						.foregroundColor(.secondary)
						.padding(.top, 1)
				}
			}

			Divider()

			VStack(alignment: .leading, spacing: 16) {
				Text("Resources")
					.font(.headline)
					.foregroundColor(.primary)

				VStack(spacing: 8) {
					linkButton(
						title: "Website",
						subtitle: "Visit the official website",
						icon: "globe",
						url: AppConstants.URLs.website
					)

					linkButton(
						title: "GitHub Repository",
						subtitle: "View source code and contribute",
						icon: "chevron.left.slash.chevron.right",
						url: AppConstants.URLs.gitHubRepository
					)

					linkButton(
						title: "Report Issues",
						subtitle: "Found a bug? Let us know",
						icon: "exclamationmark.triangle",
						url: AppConstants.URLs.gitHubIssues
					)
				}
			}
		}
	}

	@ViewBuilder
	private func settingRow<Content: View>(title: String, subtitle: String, content: Content) -> some View {
		HStack(alignment: .center, spacing: 16) {
			VStack(alignment: .leading, spacing: 2) {
				Text(title)
					.font(.body)
					.foregroundColor(.primary)
				Text(subtitle)
					.font(.footnote)
					.foregroundColor(.secondary)
			}
			.frame(maxWidth: .infinity, alignment: .leading)

			content
		}
		.padding(.vertical, 8)
		.padding(.horizontal, 12)
		.background(
			RoundedRectangle(cornerRadius: 8)
				.fill(Color(NSColor.controlBackgroundColor).opacity(0.5))
		)
	}

	@ViewBuilder
	private func linkButton(title: String, subtitle: String, icon: String, url: String) -> some View {
		Button(action: { openURL(url) }) {
			HStack(spacing: 12) {
				Image(systemName: icon)
					.frame(width: 20, height: 20)

				VStack(alignment: .leading, spacing: 2) {
					Text(title)
						.font(.body)
						.foregroundColor(.primary)
					Text(subtitle)
						.font(.footnote)
				}

				Spacer()

				Image(systemName: "arrow.up.right")
					.font(.footnote)
			}
			.padding(.vertical, 8)
			.padding(.horizontal, 12)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.background(
			RoundedRectangle(cornerRadius: 8)
				.fill(Color(NSColor.controlBackgroundColor).opacity(0.3))
		)
		.onHover { hovering in
			if hovering {
				NSCursor.pointingHand.push()
			} else {
				NSCursor.pop()
			}
		}
	}

	// MARK: - Helper Functions

	private func checkForUpdates() {
		Task {
			do {
				try await updateService.checkForUpdates()

				if updateService.updateAvailable {
					showUpdateAlert = true
				}
			} catch {
				// Error message is already set in the UpdateService
			}
		}
	}

	private func openURL(_ urlString: String) {
		if let url = URL(string: urlString) {
			NSWorkspace.shared.open(url)
		}
	}
}

/// Segmented usage bar with a wrapping legend, styled after the macOS System
/// Settings storage panel. Zero-byte categories render no segment but keep
/// their legend entry; the gray tail is the remaining free space under the cap.
/// When favorites push usage past the cap (they are eviction-protected), a
/// notice appears below the legend explaining the excess.
private struct StorageBreakdownBar: View {
	let breakdown: ClipboardManager.StorageBreakdown
	let capBytes: Int64

	private struct Segment {
		let color: Color
		let bytes: Int64
	}

	private var segments: [Segment] {
		var list = [
			Segment(color: .blue, bytes: breakdown.imagesBytes),
			Segment(color: .orange, bytes: breakdown.filesBytes),
			Segment(color: .green, bytes: breakdown.textBytes),
			Segment(color: .purple, bytes: breakdown.favoritesBytes)
		].filter { $0.bytes > 0 }

		let freeBytes = capBytes - breakdown.usedBytes
		if freeBytes > 0 {
			list.append(Segment(color: Color(NSColor.systemGray), bytes: freeBytes))
		}
		return list
	}

	/// Over-cap (favorites protected) keeps the bar at 100% by scaling
	/// everything against the larger of cap and used.
	private var denominator: Int64 {
		max(capBytes, breakdown.usedBytes)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			GeometryReader { geo in
				HStack(spacing: 0) {
					ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
						Rectangle()
							.fill(segment.color)
							.frame(width: geo.size.width * fraction(of: segment.bytes))
					}
				}
			}
			.frame(height: 20)
			.clipShape(RoundedRectangle(cornerRadius: 6))

			LazyVGrid(
				columns: [GridItem(.adaptive(minimum: 110), spacing: 8)],
				alignment: .leading,
				spacing: 6
			) {
				legendEntry(color: .blue, label: "Images", bytes: breakdown.imagesBytes, count: breakdown.imagesCount)
				legendEntry(color: .orange, label: "Files", bytes: breakdown.filesBytes, count: breakdown.filesCount)
				legendEntry(color: .green, label: "Text", bytes: breakdown.textBytes, count: breakdown.textCount)
				legendEntry(color: .purple, label: "Favorites", bytes: breakdown.favoritesBytes, count: breakdown.favoritesCount)
			}

			if breakdown.usedBytes > capBytes {
				let excess = ByteCountFormatter.string(fromByteCount: breakdown.usedBytes - capBytes, countStyle: .file)
				Label("Favorites keep usage \(excess) past the limit. Un-favorite items to free space.", systemImage: "exclamationmark.triangle.fill")
					.font(.caption)
					.foregroundColor(.orange)
					.transition(.opacity.combined(with: .move(edge: .top)))
			}
		}
		.animation(.easeInOut(duration: 0.25), value: breakdown)
	}

	private func fraction(of bytes: Int64) -> CGFloat {
		guard denominator > 0 else { return 0 }
		return CGFloat(Double(bytes) / Double(denominator))
	}

	private func legendEntry(color: Color, label: String, bytes: Int64, count: Int) -> some View {
		HStack(spacing: 5) {
			Circle()
				.fill(color)
				.frame(width: 8, height: 8)
			VStack(alignment: .leading, spacing: 1) {
				Text(label)
					.foregroundColor(.secondary)
				Text("\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) · \(count)")
					.foregroundColor(.secondary)
			}
		}
		.font(.caption2)
		.help(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
	}
}
