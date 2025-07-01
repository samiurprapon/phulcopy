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

	// General tab storage
	@AppStorage("rememberClippings") private var rememberClippings: Int = 100
	@AppStorage("displayClippings") private var displayClippings: Int = 50
	@AppStorage("startAtStartup") private var startAtStartup: Bool = true
	@AppStorage("autoCheckUpdates") private var autoCheckUpdates: Bool = true

	@State private var rememberClippingsNumber: NSNumber = 100
	@State private var displayClippingsNumber: NSNumber = 50
	@State private var selectedTab = 0
	@State private var isCheckingForUpdates = false
	@State private var updateMessage = ""
	@State private var showUpdateAlert = false

	var body: some View {
		VStack(spacing: 0) {
			// Header with back button
			HStack {
				Button(action: {
					withAnimation(.smooth(duration: 0.3)) {
						showingSettings = false
					}
				}) {
					HStack(spacing: 4) {
						Image(systemName: "chevron.left")
							.font(.system(size: 14, weight: .medium))
						Text("Back")
							.font(.system(size: 14, weight: .medium))
					}
					// .foregroundColor(.accentColor)
				}
				.buttonStyle(.borderless)
				.help("Back to clipboard")

				Spacer()

				Text("Settings")
					.font(.headline)
					.fontWeight(.semibold)

				Spacer()

				// Hidden spacer to center the title
				HStack(spacing: 4) {
					Image(systemName: "chevron.left")
						.font(.system(size: 14, weight: .medium))
					Text("Back")
						.font(.system(size: 14, weight: .medium))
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
		}
	}

	private var generalTab: some View {
		VStack(alignment: .leading, spacing: 24) {
			// Clipboard Settings Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Clipboard Settings")
					.font(.headline)
					.foregroundColor(.primary)

				VStack(spacing: 12) {
					settingRow(
						title: "Remember",
						subtitle: "Number of clipboard items to store",
						content: AnyView(
							HStack {
								TextField("", value: $rememberClippingsNumber, formatter: numberFormatter)
									.frame(width: 60)
									.textFieldStyle(.roundedBorder)
									.multilineTextAlignment(.center)
									.onChange(of: rememberClippingsNumber) { oldVal, newVal in
										let val = newVal.intValue
										if val >= 1 && val <= 1000 {
											rememberClippings = val
										}
									}
								Text("items")
									.foregroundColor(.secondary)
							}
						)
					)

					settingRow(
						title: "Display",
						subtitle: "Number of items shown in the menu",
						content: AnyView(
							HStack {
								TextField("", value: $displayClippingsNumber, formatter: numberFormatter)
									.frame(width: 60)
									.textFieldStyle(.roundedBorder)
									.multilineTextAlignment(.center)
									.onChange(of: displayClippingsNumber) { oldVal, newVal in
										let val = newVal.intValue
										if val >= 1 && val <= 1000 {
											displayClippings = val
										}
									}
								Text("items")
									.foregroundColor(.secondary)
							}
						)
					)
				}
			}

			Divider()

			// System Settings Section
			VStack(alignment: .leading, spacing: 16) {
				Text("System")
					.font(.headline)
					.foregroundColor(.primary)

				settingRow(
					title: "Launch at Login",
					subtitle: "Start Phulcopy automatically when you log in",
					content: AnyView(
						Toggle("", isOn: $startAtStartup)
							.toggleStyle(.switch)
					)
				)
			}

			Spacer(minLength: 20)
		}
	}

	private var updatesTab: some View {
		VStack(alignment: .leading, spacing: 24) {
			// Update Settings Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Update Settings")
					.font(.headline)
					.foregroundColor(.primary)

				settingRow(
					title: "Automatic Updates",
					subtitle: "Check for updates automatically on startup",
					content: AnyView(
						Toggle("", isOn: $autoCheckUpdates)
							.toggleStyle(.switch)
					)
				)
			}

			Divider()

			// Manual Update Check Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Check for Updates")
					.font(.headline)
					.foregroundColor(.primary)

				VStack(alignment: .leading, spacing: 12) {
					Text("Current Version: 1.0.0")
						.font(.subheadline)
						.foregroundColor(.secondary)

					Button(action: checkForUpdates) {
						HStack {
							if isCheckingForUpdates {
								ProgressView()
									.scaleEffect(0.8)
									.frame(width: 16, height: 16)
							} else {
								Image(systemName: "arrow.clockwise")
							}
							Text(isCheckingForUpdates ? "Checking..." : "Check for Updates")
						}
						.frame(maxWidth: .infinity)
					}
					.buttonStyle(.borderedProminent)
					.disabled(isCheckingForUpdates)

					if !updateMessage.isEmpty {
						Text(updateMessage)
							.font(.caption)
							.foregroundColor(updateMessage.contains("available") ? .green : .secondary)
							.padding(.top, 4)
					}
				}
				.padding(.vertical, 8)
			}

			Spacer(minLength: 20)
		}
		.alert("Update Available", isPresented: $showUpdateAlert) {
			Button("Download") {
				openURL("https://github.com/samiurprapon/Phulcopy/releases/latest")
			}
			Button("Later") {}
		} message: {
			Text(updateMessage)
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
					Text("Phulcopy")
						.font(.largeTitle)
						.fontWeight(.bold)
						.foregroundColor(.primary)

					Text("Healthy clipboard")
						.font(.body)
						.foregroundColor(.secondary)
						.fixedSize(horizontal: false, vertical: true)

                    Text("Version \(AppVersion.versionString)")
                        .font(.subheadline)
                        .foregroundColor(.primary)
                        .padding(.top, 4)
                    
					Text("© \(String(Calendar.current.component(.year, from: Date()))) Samiur Prapon")
						.font(.footnote)
						.foregroundColor(.secondary)
						.padding(.top, 1)
				}

				//                Spacer()
			}

			Divider()

			// Links Section
			VStack(alignment: .leading, spacing: 16) {
				Text("Resources")
					.font(.headline)
					.foregroundColor(.primary)

				VStack(spacing: 8) {
					linkButton(
						title: "Website",
						subtitle: "Visit the official website",
						icon: "globe",
						url: "https://prapon.io/Phulcopy/"
					)

					linkButton(
						title: "GitHub Repository",
						subtitle: "View source code and contribute",
						icon: "chevron.left.slash.chevron.right",
						url: "https://github.com/samiurprapon/Phulcopy"
					)

					linkButton(
						title: "Report Issues",
						subtitle: "Found a bug? Let us know",
						icon: "exclamationmark.triangle",
						url: "https://github.com/samiurprapon/Phulcopy/issues"
					)
				}
			}
		}
	}

	@ViewBuilder
	private func settingRow(title: String, subtitle: String, content: AnyView) -> some View {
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
		isCheckingForUpdates = true
		updateMessage = ""

		// Simulate update check (replace with actual implementation)
		DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
			isCheckingForUpdates = false

			// Simulate random result for demo
			let hasUpdate = Bool.random()

			if hasUpdate {
				updateMessage = "A new version (1.1.0) is available!"
				showUpdateAlert = true
			} else {
				updateMessage = "You're using the latest version."
			}
		}

		// TODO: Implement actual update checking logic
		// This could involve:
		// 1. Making a network request to your releases API
		// 2. Comparing version numbers
		// 3. Showing appropriate UI based on results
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
