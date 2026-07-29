//
//  SettingsView.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//

import Foundation
import SwiftUI

struct SettingsView: View {
	@Binding var showingSettings: Bool
	@EnvironmentObject var updateService: UpdateService

	// General tab storage
	@AppStorage(AppConstants.UserDefaultsKeys.rememberClippings) private var rememberClippings: Int = AppConstants.Clipboard.defaultStorageLimit
	@AppStorage(AppConstants.UserDefaultsKeys.displayClippings) private var displayClippings: Int = AppConstants.Clipboard.defaultDisplayLimit
	@AppStorage(AppConstants.UserDefaultsKeys.startAtStartup) private var startAtStartup: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.autoCheckUpdates) private var autoCheckUpdates: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.copiedMessageDuration) private var copiedMessageDuration: Double = AppConstants.Password.defaultCopiedMessageDuration
	@AppStorage(AppConstants.UserDefaultsKeys.closePopoverAfterCopy) private var closePopoverAfterCopy: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.passwordMaskedByDefault) private var passwordMaskedByDefault: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.autoRegenerateEnabled) private var autoRegenerateEnabled: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.autoRegenerateInterval) private var autoRegenerateInterval: Double = AppConstants.Password.defaultAutoRegenInterval
	@AppStorage(AppConstants.UserDefaultsKeys.popoverWidth) private var popoverWidth: Int = AppConstants.UI.defaultPopoverWidth
	@AppStorage(AppConstants.UserDefaultsKeys.popoverHeight) private var popoverHeight: Int = AppConstants.UI.defaultPopoverHeight
	@AppStorage(AppConstants.UserDefaultsKeys.fontSize) private var fontSize: Int = AppConstants.UI.defaultFontSize
	@AppStorage(AppConstants.UserDefaultsKeys.autoScaleFont) private var autoScaleFont: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.fontFamily) private var fontFamily: String = AppConstants.UI.systemFontFamily

	@State private var rememberClippingsNumber: NSNumber = NSNumber(value: AppConstants.Clipboard.defaultStorageLimit)
	@State private var displayClippingsNumber: NSNumber = NSNumber(value: AppConstants.Clipboard.defaultDisplayLimit)
	@State private var selectedTab = 0
	@State private var showUpdateAlert = false
	@State private var availableFamilies: [String] = []

	var body: some View {
		VStack(spacing: 0) {
			// Header with back button
			HStack {
				Button(action: {
					showingSettings = false
				}) {
					HStack(spacing: 4) {
						Image(systemName: "chevron.left")
							.appFont(.iconButton).fontWeight(.medium)
						Text("Back")
							.appFont(.iconButton).fontWeight(.medium)
					}
					// .foregroundColor(.accentColor)
				}
				.buttonStyle(.borderless)
				.help("Back to clipboard")

				Spacer()

				Text("Settings")
					.appFont(.headline)
					.fontWeight(.semibold)

				Spacer()

				// Hidden spacer to center the title
				HStack(spacing: 4) {
					Image(systemName: "chevron.left")
						.appFont(.iconButton).fontWeight(.medium)
					Text("Back")
						.appFont(.iconButton).fontWeight(.medium)
				}
				.opacity(0)
			}
			.padding(.horizontal, 16)
			.padding(.vertical, 12)
			.background(Color(NSColor.controlBackgroundColor))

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
			rememberClippingsNumber = NSNumber(value: rememberClippings)
			displayClippingsNumber = NSNumber(value: displayClippings)
			if availableFamilies.isEmpty {
				availableFamilies = AppFont.availableFamilies()
			}
		}
	}

	private var generalTab: some View {
		VStack(alignment: .leading, spacing: 24) {
			// Window Size Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Window Size")
					.appFont(.headline)
					.foregroundColor(.primary)

				VStack(spacing: 12) {
					settingRow(
						title: "Width",
						subtitle: "Width of the popover window",
						content:
							Stepper(value: $popoverWidth, in: AppConstants.UI.minPopoverWidth...AppConstants.UI.maxPopoverWidth, step: 10) {
								Text("\(min(max(popoverWidth, AppConstants.UI.minPopoverWidth), AppConstants.UI.maxPopoverWidth)) pt")
									.monospacedDigit()
									.frame(width: 56, alignment: .trailing)
							}
					)

					settingRow(
						title: "Height",
						subtitle: "Height of the popover window",
						content:
							Stepper(value: $popoverHeight, in: AppConstants.UI.minPopoverHeight...AppConstants.UI.maxPopoverHeight, step: 10) {
								Text("\(min(max(popoverHeight, AppConstants.UI.minPopoverHeight), AppConstants.UI.maxPopoverHeight)) pt")
									.monospacedDigit()
									.frame(width: 56, alignment: .trailing)
							}
					)
				}
			}

			// Font Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Font")
					.appFont(.headline)
					.foregroundColor(.primary)

				VStack(spacing: 12) {
					settingRow(
						title: "Family",
						subtitle: "Typeface used across the whole app",
						content:
							Picker("Font", selection: $fontFamily) {
								Text(AppConstants.UI.systemFontFamily).tag(AppConstants.UI.systemFontFamily)
								ForEach(availableFamilies, id: \.self) { Text($0).tag($0) }
							}
							.pickerStyle(.menu)
							.labelsHidden()
					)

					settingRow(
						title: "Auto-Scale",
						subtitle: "Size text to match the window size",
						content:
							Toggle("", isOn: $autoScaleFont)
								.toggleStyle(.switch)
					)

					settingRow(
						title: "Font Size",
						subtitle: autoScaleFont ? "Disable auto-scale to set manually" : "Base size for list and search text",
						content:
							Stepper(value: $fontSize,
									in: AppConstants.UI.minFontSize...AppConstants.UI.maxFontSize,
									step: 1) {
								Text("\(fontSize) pt")
									.monospacedDigit()
									.frame(width: 56, alignment: .trailing)
							}
							.disabled(autoScaleFont)
					)

					Button(action: resetAppearance) {
						Text("Reset to Defaults")
							.frame(maxWidth: .infinity)
					}
					.buttonStyle(.bordered)
					.help("Restore default window size and font")
				}
			}

			Divider()

			// Clipboard Settings Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Clipboard Settings")
					.appFont(.headline)
					.foregroundColor(.primary)

				VStack(spacing: 12) {
					settingRow(
						title: "Remember",
						subtitle: "Number of clipboard items to store",
						content:
							HStack {
								TextField("", value: $rememberClippingsNumber, formatter: numberFormatter)
									.frame(width: 60)
									.textFieldStyle(.roundedBorder)
									.multilineTextAlignment(.center)
									.onChange(of: rememberClippingsNumber) { oldVal, newVal in
										let val = newVal.intValue
										if val >= AppConstants.Clipboard.minStorageLimit && val <= AppConstants.Clipboard.maxStorageLimit {
											DispatchQueue.main.async {
												rememberClippings = val
											}
										}
									}
								Text("items")
									.foregroundColor(.secondary)
							}
					)

					settingRow(
						title: "Display",
						subtitle: "Number of items shown in the menu",
						content:
							HStack {
								TextField("", value: $displayClippingsNumber, formatter: numberFormatter)
									.frame(width: 60)
									.textFieldStyle(.roundedBorder)
									.multilineTextAlignment(.center)
									.onChange(of: displayClippingsNumber) { oldVal, newVal in
										let val = newVal.intValue
										if val >= AppConstants.Clipboard.minStorageLimit && val <= AppConstants.Clipboard.maxStorageLimit {
											DispatchQueue.main.async {
												displayClippings = val
											}
										}
									}
								Text("items")
									.foregroundColor(.secondary)
							}
					)
				}
			}

			Divider()

			// Privacy Settings Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Privacy")
					.appFont(.headline)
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

			// System Settings Section
			VStack(alignment: .leading, spacing: 16) {
				Text("System")
					.appFont(.headline)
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

			// Password Generator Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Password Generator")
					.appFont(.headline)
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
			// Update Settings Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Update Settings")
					.appFont(.headline)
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

			// Manual Update Check Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Check for Updates")
					.appFont(.headline)
					.foregroundColor(.primary)

				VStack(alignment: .leading, spacing: 12) {
					Text("Current Version: \(AppVersion.versionString)")
						.appFont(.subheadline)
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
							.appFont(.caption)
							.foregroundColor(updateService.updateAvailable ? .green : .secondary)
							.padding(.top, 4)
					}

					// Download progress view
					if updateService.isDownloadingUpdate {
						VStack(spacing: 8) {
							Text("Downloading: \(Int(updateService.downloadProgress * 100))%")
								.appFont(.caption)
								.foregroundColor(.secondary)

							ProgressView(value: updateService.downloadProgress)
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
			// App Info Section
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
						.appFont(.largeTitle)
						.fontWeight(.bold)
						.foregroundColor(.primary)

					Text(AppConstants.appTagline)
						.appFont(.body)
						.foregroundColor(.secondary)
						.fixedSize(horizontal: false, vertical: true)

                    Text("Version \(AppVersion.versionString)")
                        .appFont(.subheadline)
                        .foregroundColor(.primary)
                        .padding(.top, 4)

					Text("© \(String(Calendar.current.component(.year, from: Date()))) \(AppConstants.authorName)")
						.appFont(.footnote)
						.foregroundColor(.secondary)
						.padding(.top, 1)
				}

				//                Spacer()
			}

			Divider()

			// Links Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Resources")
					.appFont(.headline)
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
					.appFont(.body)
					.foregroundColor(.primary)
				Text(subtitle)
					.appFont(.footnote)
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
						.appFont(.body)
						.foregroundColor(.primary)
					Text(subtitle)
						.appFont(.footnote)
				}

				Spacer()

				Image(systemName: "arrow.up.right")
					.appFont(.footnote)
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

	private func resetAppearance() {
		popoverWidth = AppConstants.UI.defaultPopoverWidth
		popoverHeight = AppConstants.UI.defaultPopoverHeight
		fontFamily = AppConstants.UI.systemFontFamily
		fontSize = AppConstants.UI.defaultFontSize
		autoScaleFont = false
	}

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

	private var numberFormatter: NumberFormatter {
		let formatter = NumberFormatter()
		formatter.minimum = 1
		formatter.maximum = 1000
		formatter.allowsFloats = false
		return formatter
	}
}
