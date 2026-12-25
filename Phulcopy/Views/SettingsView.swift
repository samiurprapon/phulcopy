/*
 SettingsView.swift
 Phulcopy

 Created by Samiur Prapon on 31/5/25.
*/

import Foundation
import SwiftUI

/// Case order is the rail order.
private enum SettingsSection: CaseIterable {
  case general, clipboard, passwords, updates, about

  enum Group { case app, security, info }

  var group: Group {
    switch self {
    case .general, .clipboard: .app
    case .passwords: .security
    case .updates, .about: .info
    }
  }

  var title: String {
    switch self {
    case .general: "General"
    case .clipboard: "Clipboard"
    case .passwords: "Passwords"
    case .updates: "Updates"
    case .about: "About"
    }
  }

  var subtitle: String {
    switch self {
    case .general: "Appearance, privacy and startup"
    case .clipboard: "History and storage"
    case .passwords: "Password generator"
    case .updates: "Version \(AppConstants.appVersion)"
    case .about: AppConstants.appTagline
    }
  }

  var icon: String {
    switch self {
    case .general: "gearshape"
    case .clipboard: "doc.on.clipboard"
    case .passwords: "key.horizontal"
    case .updates: "arrow.triangle.2.circlepath"
    case .about: "info.circle"
    }
  }

  var selectedIcon: String {
    switch self {
    case .general: "gearshape.fill"
    case .clipboard: "doc.on.clipboard.fill"
    case .passwords: "key.horizontal.fill"
    case .updates: "arrow.triangle.2.circlepath"
    case .about: "info.circle.fill"
    }
  }
}

struct SettingsView: View {
  @Binding var showingSettings: Bool
  @Environment(UpdateService.self) private var updateService
  @Environment(ClipboardManager.self) private var clipboardManager
  @Environment(\.themeAccent) private var accent
  @AppStorage(AppConstants.UserDefaultsKeys.appearanceMode) private var appearanceMode: AppearanceMode = .system
  @AppStorage(AppConstants.UserDefaultsKeys.accentTheme) private var accentTheme: AccentTheme = .leaf

  @AppStorage(AppConstants.UserDefaultsKeys.rememberClippings) private var rememberClippings: Int = AppConstants
    .Clipboard.defaultStorageLimit
  @AppStorage(AppConstants.UserDefaultsKeys.displayClippings) private var displayClippings: Int = AppConstants
    .Clipboard.defaultDisplayLimit
  @AppStorage(AppConstants.UserDefaultsKeys.maxStorageMB) private var maxStorageMB: Int = AppConstants.Storage
    .defaultMaxStorageMB
  @AppStorage(AppConstants.UserDefaultsKeys.autoCheckUpdates) private var autoCheckUpdates: Bool = AppConstants.Update
    .defaultAutoCheckUpdates
  @AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
  @AppStorage(AppConstants.UserDefaultsKeys.showFullClipboardContent) private var showFullContent: Bool = false
  @AppStorage(AppConstants.UserDefaultsKeys.copyNoticeDuration) private var copyNoticeDuration: Double = AppConstants
    .Password.defaultNoticeDuration
  @AppStorage(AppConstants.UserDefaultsKeys.closeAfterCopy) private var closeAfterCopy: Bool = false
  @AppStorage(AppConstants.UserDefaultsKeys.maskByDefault) private var maskByDefault: Bool = false
  @AppStorage(AppConstants.UserDefaultsKeys.autoRegenEnabled) private var autoRegenEnabled: Bool = false
  @AppStorage(AppConstants.UserDefaultsKeys.autoRegenInterval) private var autoRegenInterval: Double = AppConstants
    .Password.defaultAutoRegenInterval
  @AppStorage(AppConstants.UserDefaultsKeys.globalShortcutEnabled) private var globalShortcutEnabled: Bool = true
  @AppStorage(AppConstants.UserDefaultsKeys.globalShortcutKeyCode) private var shortcutKeyCode: Int =
    GlobalShortcutManager.defaultKeyCode
  @AppStorage(AppConstants.UserDefaultsKeys.globalShortcutModifiers) private var shortcutModifiers: Int =
    GlobalShortcutManager.defaultModifiers
  @AppStorage(AppConstants.UserDefaultsKeys.globalShortcutLabel) private var shortcutLabel: String =
    GlobalShortcutManager.defaultLabel
  @AppStorage(AppConstants.UserDefaultsKeys.popoverWidth) private var popoverWidth: Int = AppConstants.UI
    .defaultPopoverWidth
  @AppStorage(AppConstants.UserDefaultsKeys.popoverHeight) private var popoverHeight: Int = AppConstants.UI
    .defaultPopoverHeight
  @AppStorage(AppConstants.UserDefaultsKeys.fontFamily) private var fontFamily: String = AppConstants.UI
    .systemFontFamily
  @AppStorage(AppConstants.UserDefaultsKeys.fontSize) private var fontSize: Int = AppConstants.UI.defaultFontSize
  @AppStorage(AppConstants.UserDefaultsKeys.autoScaleFont) private var autoScaleFont: Bool = false
  @State private var launchAtLogin = false
  @State private var needsLoginApproval = false
  @State private var launchAtLoginError: String?
  @State private var shortcutConflict = false
  @State private var fontFamilies: [String] = []

  @State private var selectedSection: SettingsSection = .general
  private struct StorageKey: Equatable {
    let history: [ClipboardItem]
    let favorites: [ClipboardItem]
    let revision: Int
  }

  @State private var breakdown = StorageBreakdown(
    imagesBytes: 0, filesBytes: 0, textBytes: 0, favoritesBytes: 0
  )

  var body: some View {
    HStack(spacing: 0) {
      sidebar
      Divider()
      VStack(spacing: 0) {
        PaneHeader(title: selectedSection.title, subtitle: selectedSection.subtitle) {
          EmptyView()
        }
        ScrollView {
          Group {
            switch selectedSection {
            case .general: generalSection
            case .clipboard:
              clipboardSection
                .task(
                  id: StorageKey(
                    history: clipboardManager.clipboardItems,
                    favorites: clipboardManager.favoriteItems,
                    revision: clipboardManager.storageRevision)
                ) {
                  let usage = await clipboardManager.storageBreakdownForDisplay()
                  guard !Task.isCancelled else { return }
                  breakdown = usage
                }
            case .passwords: passwordsSection
            case .updates: updatesSection
            case .about: aboutSection
            }
          }
          .padding(.horizontal, 16)
          .padding(.bottom, 16)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(Theme.contentBackground)
    .onAppear {
      if fontFamilies.isEmpty {
        fontFamilies = AppFont.availableFamilies()
      }
      shortcutConflict = GlobalShortcutManager.isReservedBySystem(
        keyCode: shortcutKeyCode, modifiers: shortcutModifiers
      )
      refreshLaunchAtLogin()
      clampDisplayToRemember()
    }
    // Catches a change made in System Settings while this pane was open.
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      refreshLaunchAtLogin()
    }
    .onChange(of: rememberClippings) {
      clampDisplayToRemember()
      clipboardManager.applyHistoryLimit()
    }
    .onChange(of: maxStorageMB) {
      clipboardManager.applyStorageLimit()
    }
  }

  // MARK: - State & Storage Helpers

  private func refreshLaunchAtLogin() {
    launchAtLogin = LaunchAtLogin.isRegistered
    needsLoginApproval = LaunchAtLogin.needsApproval
  }

  /// Re-reads the state afterwards, so a refused change snaps back.
  private var loginBinding: Binding<Bool> {
    Binding(
      get: { launchAtLogin },
      set: { enabled in
        do {
          try LaunchAtLogin.setRegistered(enabled)
          launchAtLoginError = nil
        } catch {
          launchAtLoginError = error.localizedDescription
        }
        refreshLaunchAtLogin()
      }
    )
  }

  /// Only Remember items are stored, so a higher Display limit would do nothing.
  /// Also repairs values saved by older versions.
  private func clampDisplayToRemember() {
    if displayClippings > rememberClippings {
      displayClippings = rememberClippings
    }
  }

  private var storageCapBytes: Int64 {
    Int64(maxStorageMB) * 1_000_000
  }

  /// Snaps to a valid option, because older versions could save other values.
  private var storageCapBinding: Binding<Int> {
    Binding(
      get: { nearestStorageOption(to: maxStorageMB) },
      set: { maxStorageMB = $0 }
    )
  }

  private func nearestStorageOption(to mb: Int) -> Int {
    AppConstants.Storage.storageOptionsMB.min {
      abs($0 - mb) < abs($1 - mb)
    } ?? AppConstants.Storage.defaultMaxStorageMB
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
    if isOverCap { return Theme.danger }
    if usedFraction >= AppConstants.Storage.warningThreshold { return Theme.warning }
    return .primary
  }

  private var usedPercentText: String {
    "\(Int((usedFraction * 100).rounded()))%"
  }

  // MARK: - Sidebar

  private var sidebar: some View {
    SidebarRail {
      SidebarButton(systemImage: "chevron.left", title: "Back") {
        showingSettings = false
      }
      .padding(.bottom, 4)

      SidebarDivider()
      sectionButtons(.app)
      SidebarDivider()
      sectionButtons(.security)
      SidebarDivider()
      sectionButtons(.info)
    } bottom: {
      // Same slot as the main rail's gear so it toggles Settings closed.
      SidebarButton(systemImage: "gear", title: "Close Preferences") {
        showingSettings = false
      }
      SidebarButton(systemImage: "power", title: "Quit Phulcopy") {
        NSApplication.shared.terminate(nil)
      }
    }
  }

  private func sectionButtons(_ group: SettingsSection.Group) -> some View {
    ForEach(SettingsSection.allCases.filter { $0.group == group }, id: \.self) { section in
      SidebarButton(
        systemImage: selectedSection == section ? section.selectedIcon : section.icon,
        title: section.title,
        isSelected: selectedSection == section
      ) {
        selectedSection = section
      }
    }
  }

  // MARK: - Sections

  private var generalSection: some View {
    VStack(alignment: .leading, spacing: 20) {
      settingsGroup("Appearance") {
        settingRow(
          title: "Theme",
          subtitle: "Follow macOS or override",
          content:
            Picker("Theme", selection: $appearanceMode) {
              ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        )

        accentPicker
      }

      settingsGroup("Privacy") {
        settingRow(
          title: "Private Mode",
          subtitle: "Stop capturing new clipboard copies until turned off",
          content:
            Toggle("", isOn: $privateMode)
            .toggleStyle(.switch)
        )
      }

      settingsGroup("Shortcut") {
        shortcutCard

        if globalShortcutEnabled && shortcutConflict {
          Label(
            "Unavailable or reserved by macOS. Pick a different shortcut.",
            systemImage: "exclamationmark.triangle.fill"
          )
          .font(.footnote)
          .foregroundStyle(Theme.warning)
          .padding(.horizontal, 12)
        }
      }

      settingsGroup("Window & Text") {
        settingRow(
          title: "Width",
          subtitle: "Window width for the popover and shortcut window",
          content:
            Stepper(
              value: $popoverWidth, in: AppConstants.UI.minPopoverWidth...AppConstants.UI.maxPopoverWidth,
              step: 10
            ) {
              Text("\(popoverWidth) pt")
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
            }
        )

        settingRow(
          title: "Height",
          subtitle: "Window height for the popover and shortcut window",
          content:
            Stepper(
              value: $popoverHeight,
              in: AppConstants.UI.minPopoverHeight...AppConstants.UI.maxPopoverHeight, step: 10
            ) {
              Text("\(popoverHeight) pt")
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
            }
        )

        settingRow(
          title: "Font Family",
          subtitle: "Typeface for list and search text; codes stay monospaced",
          content:
            Picker("Font", selection: $fontFamily) {
              Text(AppConstants.UI.systemFontFamily).tag(AppConstants.UI.systemFontFamily)
              ForEach(fontFamilies, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        )

        settingRow(
          title: "Auto-Scale Text",
          subtitle: "Size text to match the window size",
          content:
            Toggle("", isOn: $autoScaleFont)
            .toggleStyle(.switch)
        )

        settingRow(
          title: "Font Size",
          subtitle: autoScaleFont
            ? "Disable auto-scale to set manually" : "Base size for list and search text",
          content:
            Stepper(
              value: $fontSize, in: AppConstants.UI.minFontSize...AppConstants.UI.maxFontSize, step: 1
            ) {
              Text("\(fontSize) pt")
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
            }
            .disabled(autoScaleFont)
        )

        Button(action: resetAppearance) {
          Label("Reset to Defaults", systemImage: "arrow.counterclockwise")
            .font(.callout)
        }
        .buttonStyle(.borderless)
        .padding(.leading, 12)
        .help("Reset window size and text settings")
      }

      settingsGroup("System") {
        settingRow(
          title: "Launch at Login",
          subtitle: "Start Phulcopy automatically when you log in",
          content:
            Toggle("", isOn: loginBinding)
            .toggleStyle(.switch)
        )

        if needsLoginApproval {
          Button("Allow Phulcopy in System Settings…", action: LaunchAtLogin.openSystemSettings)
            .buttonStyle(.link)
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
        } else if let launchAtLoginError {
          Label(launchAtLoginError, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(Theme.warning)
            .padding(.horizontal, 12)
        }
      }

      settingsGroup("Copy Feedback") {
        settingRow(
          title: "Copied Message",
          subtitle: "How long the copied confirmation stays on screen",
          content:
            Stepper(
              value: $copyNoticeDuration,
              in: AppConstants.Password.minNoticeDuration...AppConstants.Password.maxNoticeDuration,
              step: 0.5
            ) {
              Text("\(copyNoticeDuration, specifier: "%.1f") s")
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
            }
        )

        settingRow(
          title: "Close on Copy",
          subtitle: "Dismiss the popover after copying a password or code",
          content:
            Toggle("", isOn: $closeAfterCopy)
            .toggleStyle(.switch)
        )
      }
    }
  }

  private var clipboardSection: some View {
    VStack(alignment: .leading, spacing: 20) {
      settingsGroup("History") {
        settingRow(
          title: "Remember",
          subtitle: "Number of clipboard items to store",
          content:
            Stepper(
              value: $rememberClippings,
              in: AppConstants.Clipboard.minStorageLimit...AppConstants.Clipboard.maxStorageLimit
            ) {
              Text("\(rememberClippings)")
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
            }
        )

        settingRow(
          title: "Display",
          subtitle: "Number of items shown in the menu (at most Remember)",
          content:
            Stepper(
              value: $displayClippings, in: AppConstants.Clipboard.minStorageLimit...rememberClippings
            ) {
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

      settingsGroup("Storage") {
        storageCard
      }
    }
  }

  private var storageCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Usage")
            .font(.body)
            .foregroundStyle(Color.primary)
          Text("Space used by clipboard history, favorites and images")
            .font(.footnote)
            .foregroundStyle(Color.secondary)
        }

        Spacer()

        VStack(alignment: .trailing, spacing: 2) {
          Text(usedPercentText)
            .font(.body.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(usageTint)
            .contentTransition(.numericText())
          Text(
            "\(ByteCountFormatter.string(fromByteCount: breakdown.usedBytes, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: storageCapBytes, countStyle: .file))"
          )
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(Color.secondary)
        }
        .animation(.easeInOut(duration: 0.25), value: breakdown)
      }

      StorageBreakdownBar(breakdown: breakdown, capBytes: storageCapBytes)

      Divider()

      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Storage Limit")
            .font(.body)
            .foregroundStyle(Color.primary)
          Text("Maximum space used by clipboard history, favorites and images")
            .font(.footnote)
            .foregroundStyle(Color.secondary)
        }

        Spacer()

        Picker("Storage Limit", selection: storageCapBinding) {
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
    .themedCard()
  }

  private var passwordsSection: some View {
    VStack(alignment: .leading, spacing: 20) {
      settingsGroup("Display") {
        settingRow(
          title: "Mask by Default",
          subtitle: "Show passwords as first 3 + ••• + last 3 by default",
          content:
            Toggle("", isOn: $maskByDefault)
            .toggleStyle(.switch)
        )
      }

      settingsGroup("Auto-Regenerate") {
        settingRow(
          title: "Auto-Regenerate",
          subtitle: "Automatically generate a new password on a timer",
          content:
            Toggle("", isOn: $autoRegenEnabled)
            .toggleStyle(.switch)
        )

        settingRow(
          title: "Interval",
          subtitle: "Seconds between automatic regenerations",
          content:
            Stepper(
              value: $autoRegenInterval,
              in: AppConstants.Password.minAutoRegenInterval...AppConstants.Password.maxAutoRegenInterval,
              step: 1.0
            ) {
              Text("\(autoRegenInterval, specifier: "%.0f") s")
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
            }
        )
        .disabled(!autoRegenEnabled)
        .opacity(autoRegenEnabled ? 1 : 0.5)
      }
    }
  }

  private var updatesSection: some View {
    VStack(alignment: .leading, spacing: 20) {
      settingsGroup("Automatic Updates") {
        settingRow(
          title: "Check on Startup",
          subtitle: AppConstants.Update.isLaunchCheckAvailable
            ? "Check for updates automatically when Phulcopy launches"
            : "Not available yet. Use Check for Updates below",
          content:
            Toggle(
              "", isOn: AppConstants.Update.isLaunchCheckAvailable ? $autoCheckUpdates : .constant(false)
            )
            .toggleStyle(.switch)
        )
        .disabled(!AppConstants.Update.isLaunchCheckAvailable)
        .opacity(AppConstants.Update.isLaunchCheckAvailable ? 1 : 0.5)
      }

      settingsGroup("Check for Updates") {
        VStack(alignment: .leading, spacing: 12) {
          Text("Current Version: \(AppConstants.appVersion)")
            .font(.subheadline)
            .foregroundStyle(Color.secondary)

          Button(action: checkForUpdates) {
            HStack {
              if updateService.isChecking {
                ProgressView()
                  .scaleEffect(0.8)
                  .frame(width: 16, height: 16)
              } else {
                Image(systemName: "arrow.clockwise")
              }
              Text(updateService.isChecking ? "Checking..." : "Check for Updates")
            }
            .frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
          .disabled(updateService.isChecking || updateService.isDownloading)

          if !updateService.statusMessage.isEmpty {
            Text(updateService.statusMessage)
              .font(.caption)
              .foregroundStyle(updateService.updateAvailable ? Theme.success : Color.secondary)
          }

          // Inline actions rather than `.alert`: alerts on a transient `NSPopover`
          // can dismiss it or open behind it.
          if updateService.updateAvailable && !updateService.isDownloading {
            HStack(spacing: 8) {
              Button("Download and Install") {
                Task {
                  await updateService.downloadAndInstallUpdate()
                }
              }
              .buttonStyle(.borderedProminent)
              .controlSize(.small)

              Button("Open in Browser") {
                updateService.openReleasePage()
              }
              .controlSize(.small)
            }
          }

          if updateService.isDownloading {
            VStack(spacing: 8) {
              Text("Downloading: \(Int(updateService.downloadProgress * 100))%")
                .font(.caption)
                .foregroundStyle(Color.secondary)

              ProgressView(value: updateService.downloadProgress)
                .progressViewStyle(.linear)
            }
          }
        }
        .padding(12)
        .themedCard()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var aboutSection: some View {
    VStack(alignment: .leading, spacing: 24) {
      HStack(alignment: .top, spacing: 20) {
        Image("Phulcopy")
          .resizable()
          .aspectRatio(contentMode: .fit)
          .frame(width: 64, height: 64)
          .padding(8)
          .background(
            RoundedRectangle(cornerRadius: Theme.Radius.xLarge + 4)
              .fill(accent.opacity(0.12))
          )

        VStack(alignment: .leading, spacing: 4) {
          Text(AppConstants.appName)
            .font(.largeTitle)
            .fontWeight(.bold)
            .foregroundStyle(Color.primary)

          Text(AppConstants.appTagline)
            .font(.body)
            .foregroundStyle(Color.secondary)
            .fixedSize(horizontal: false, vertical: true)

          Text("Version \(AppConstants.appVersion)")
            .font(.subheadline)
            .foregroundStyle(Color.primary)
            .padding(.top, 4)

          Text("© \(String(Calendar.current.component(.year, from: Date()))) \(AppConstants.authorName)")
            .font(.footnote)
            .foregroundStyle(Color.secondary)
            .padding(.top, 1)
        }
      }

      settingsGroup("Resources") {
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
    .padding(.top, 4)
  }

  private var accentPicker: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Accent Color")
          .font(.body)
        Text("\(accentTheme.title) — used for highlights, buttons and selection")
          .font(.footnote)
          .foregroundStyle(Color.secondary)
      }

      HStack(spacing: 12) {
        ForEach(AccentTheme.allCases) { theme in
          Button {
            accentTheme = theme
          } label: {
            ZStack {
              Circle()
                .fill(theme.color)
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
              if accentTheme == theme {
                Image(systemName: "checkmark")
                  .font(.system(size: 10, weight: .bold))
                  .foregroundStyle(.white)
              }
            }
            .padding(3)
            .overlay(
              Circle().strokeBorder(theme.color.opacity(accentTheme == theme ? 0.6 : 0), lineWidth: 2)
            )
            .contentShape(Circle())
          }
          .buttonStyle(.plain)
          .help(theme == .system ? "System (follows macOS accent)" : theme.title)
          .accessibilityLabel("\(theme.title) accent")
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 8)
    .padding(.horizontal, 12)
    .themedCard()
  }

  private var shortcutCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: 16) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Enable Global Shortcut")
            .font(.body)
            .foregroundStyle(Color.primary)
          Text("Open the Phulcopy window anywhere with \(shortcutLabel)")
            .font(.footnote)
            .foregroundStyle(Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Toggle("", isOn: $globalShortcutEnabled)
          .toggleStyle(.switch)
      }

      HStack(spacing: 8) {
        ShortcutRecorderField(label: shortcutLabel) { keyCode, modifiers, label in
          shortcutConflict = false
          shortcutKeyCode = keyCode
          shortcutModifiers = modifiers
          shortcutLabel = label
        }

        Button {
          let changed =
            shortcutKeyCode != GlobalShortcutManager.defaultKeyCode
            || shortcutModifiers != GlobalShortcutManager.defaultModifiers
          if changed {
            shortcutConflict = false
            shortcutKeyCode = GlobalShortcutManager.defaultKeyCode
            shortcutModifiers = GlobalShortcutManager.defaultModifiers
            shortcutLabel = GlobalShortcutManager.defaultLabel
          }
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
    .themedCard()
    .onReceive(NotificationCenter.default.publisher(for: AppConstants.Notifications.globalShortcutConflict)) { _ in
      shortcutConflict = true
    }
  }

  private func resetAppearance() {
    popoverWidth = AppConstants.UI.defaultPopoverWidth
    popoverHeight = AppConstants.UI.defaultPopoverHeight
    fontFamily = AppConstants.UI.systemFontFamily
    fontSize = AppConstants.UI.defaultFontSize
    autoScaleFont = false
  }

  private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.secondary)
      VStack(spacing: 8) {
        content()
      }
    }
  }

  @ViewBuilder
  private func settingRow<Content: View>(title: String, subtitle: String, content: Content) -> some View {
    HStack(alignment: .center, spacing: 16) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.body)
          .foregroundStyle(Color.primary)
        Text(subtitle)
          .font(.footnote)
          .foregroundStyle(Color.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      content
    }
    .padding(.vertical, 8)
    .padding(.horizontal, 12)
    .themedCard()
  }

  @ViewBuilder
  private func linkButton(title: String, subtitle: String, icon: String, url: String) -> some View {
    Button(action: { openURL(url) }) {
      HStack(spacing: 12) {
        Image(systemName: icon)
          .foregroundStyle(accent)
          .frame(width: 20, height: 20)

        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .font(.body)
            .foregroundStyle(Color.primary)
          Text(subtitle)
            .font(.footnote)
            .foregroundStyle(Color.secondary)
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
    .themedCard()
    .modifier(PointingHandCursorModifier())
  }

  // MARK: - Helper Functions

  private func checkForUpdates() {
    Task {
      do {
        try await updateService.checkForUpdates()
      } catch {
        // `UpdateService` has already set the status message.
      }
    }
  }

  private func openURL(_ urlString: String) {
    if let url = URL(string: urlString) {
      NSWorkspace.shared.open(url)
    }
  }
}

/// Applies a link cursor without leaking unbalanced `NSCursor` pushes when a
/// popover closes mid-hover.
private struct PointingHandCursorModifier: ViewModifier {
  @State private var pushed = false

  func body(content: Content) -> some View {
    if #available(macOS 15.0, *) {
      content.pointerStyle(.link)
    } else {
      content
        .onHover { hovering in
          if hovering, !pushed {
            pushed = true
            NSCursor.pointingHand.push()
          } else if !hovering, pushed {
            pushed = false
            NSCursor.pop()
          }
        }
        .onDisappear { popIfNeeded() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
          popIfNeeded()
        }
    }
  }

  private func popIfNeeded() {
    guard pushed else { return }
    pushed = false
    NSCursor.pop()
  }
}

/// Storage bar with a legend, like the one in macOS System Settings. Empty
/// categories have no segment but stay in the legend.
private struct StorageBreakdownBar: View {
  let breakdown: StorageBreakdown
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
      Segment(color: .purple, bytes: breakdown.favoritesBytes),
    ].filter { $0.bytes > 0 }

    let freeBytes = capBytes - breakdown.usedBytes
    if freeBytes > 0 {
      list.append(Segment(color: Color(NSColor.systemGray), bytes: freeBytes))
    }
    return list
  }

  /// Favorites are never evicted, so usage can exceed the cap; the bar then stays full.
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
        legendEntry(
          color: .purple, label: "Favorites", bytes: breakdown.favoritesBytes, count: breakdown.favoritesCount
        )
      }

      if breakdown.usedBytes > capBytes {
        let excess = ByteCountFormatter.string(fromByteCount: breakdown.usedBytes - capBytes, countStyle: .file)
        Label(
          "Favorites keep usage \(excess) past the limit. Un-favorite items to free space.",
          systemImage: "exclamationmark.triangle.fill"
        )
        .font(.caption)
        .foregroundStyle(Theme.warning)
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
          .foregroundStyle(Color.secondary)
        Text("\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) · \(count)")
          .foregroundStyle(Color.secondary)
      }
    }
    .font(.caption2)
    .help(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
  }
}
