/*
	PasswordGeneratorView.swift
	Phulcopy

	Generates cryptographically secure passwords and copies them to Favorites.
*/

import SwiftUI

/// The auto-regenerate countdown bar. It moves in steps, because an animation redraws the
/// window at the full refresh rate and keeps going after the window closes.
nonisolated struct RegenCountdown: Equatable {
  static let steps = 60.0

  let start: Date
  let interval: Double

  var stepDuration: Double { interval / Self.steps }

  /// 1 at the start, 0 when the next password is due.
  func remaining(at now: Date) -> Double {
    min(max(1 - now.timeIntervalSince(start) / interval, 0), 1)
  }
}

struct PasswordGeneratorView: View {
  /// Auto-regenerate pauses while this is `false`.
  let isHostVisible: Bool
  var onCopied: () -> Void

  @Environment(ClipboardManager.self) private var clipboardManager
  @Environment(\.themeAccent) private var accent

  @AppStorage(AppConstants.UserDefaultsKeys.passwordLength) private var length: Int = AppConstants.Password
    .defaultLength
  @AppStorage(AppConstants.UserDefaultsKeys.passwordUseLowercase) private var useLowercase: Bool = true
  @AppStorage(AppConstants.UserDefaultsKeys.passwordUseUppercase) private var useUppercase: Bool = true
  @AppStorage(AppConstants.UserDefaultsKeys.passwordUseDigits) private var useDigits: Bool = true
  @AppStorage(AppConstants.UserDefaultsKeys.passwordUseSymbols) private var useSymbols: Bool = true
  @AppStorage(AppConstants.UserDefaultsKeys.passwordExcludeAmbiguous) private var excludeAmbiguous: Bool = true
  @AppStorage(AppConstants.UserDefaultsKeys.maskByDefault) private var maskByDefault: Bool = false
  @AppStorage(AppConstants.UserDefaultsKeys.autoRegenEnabled) private var autoRegenEnabled: Bool = false
  @AppStorage(AppConstants.UserDefaultsKeys.autoRegenInterval) private var autoRegenInterval: Double = AppConstants
    .Password.defaultAutoRegenInterval

  @State private var password: String = ""
  @State private var isMasked: Bool = false
  /// `nil` while no regeneration is scheduled.
  @State private var countdown: RegenCountdown?
  @State private var autoRegenTimer = SingleShotTimer()

  private var currentOptions: PasswordOptions {
    PasswordOptions(
      length: length,
      useLowercase: useLowercase,
      useUppercase: useUppercase,
      useDigits: useDigits,
      useSymbols: useSymbols,
      excludeAmbiguous: excludeAmbiguous
    )
  }

  private var poolIsEmpty: Bool {
    currentOptions.characterPool.isEmpty
  }

  private var displayedPassword: String {
    isMasked ? masked(password) : password
  }

  var body: some View {
    ScrollView {
      content
        .padding(16)
    }
    .onAppear {
      isMasked = maskByDefault
      regenerate()
    }
    .onDisappear {
      disarmAutoRegen()
    }
    .onChange(of: isHostVisible) { _, visible in
      if visible {
        armAutoRegen()
      } else {
        disarmAutoRegen()
      }
    }
    .onChange(of: length) { _, _ in regenerate() }
    .onChange(of: useLowercase) { _, _ in regenerate() }
    .onChange(of: useUppercase) { _, _ in regenerate() }
    .onChange(of: useDigits) { _, _ in regenerate() }
    .onChange(of: useSymbols) { _, _ in regenerate() }
    .onChange(of: excludeAmbiguous) { _, _ in regenerate() }
    .onChange(of: autoRegenEnabled) { _, enabled in
      if enabled {
        armAutoRegen()
      } else {
        disarmAutoRegen()
      }
    }
    .onChange(of: autoRegenInterval) { _, _ in
      if autoRegenEnabled { armAutoRegen() }
    }
  }

  @ViewBuilder
  private var content: some View {
    VStack(alignment: .leading, spacing: 16) {
      readoutSection
      lengthSection
      charsetToggles
      emptyPoolHint
      regenerateButton
      Spacer(minLength: 0)
    }
  }

  // MARK: - Controls

  private var readoutSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .center, spacing: 12) {
        Text(displayedPassword.isEmpty ? "—" : displayedPassword)
          .appFont(.readout, design: .monospaced)
          .lineLimit(1)
          .minimumScaleFactor(0.5)
          .frame(maxWidth: .infinity, alignment: .leading)
          .textSelection(.enabled)
          .foregroundStyle(Color.primary)

        Button {
          isMasked.toggle()
        } label: {
          Image(systemName: isMasked ? "eye.slash" : "eye")
            .appFont(.title3)
        }
        .buttonStyle(.borderless)
        .help(isMasked ? "Reveal password" : "Hide password")

        Button(action: copyPassword) {
          Image(systemName: "doc.on.doc")
            .appFont(.title3)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
        .help("Copy and save to Favorites")
        .disabled(password.isEmpty)
      }

      strengthMeter
    }
    .padding(12)
    .themedCard()
  }

  private var lengthSection: some View {
    VStack(spacing: 6) {
      HStack {
        Text("Length")
        Spacer()
        Text("\(length)")
          .monospacedDigit()
          .foregroundStyle(Color.secondary)
      }
      Slider(
        value: Binding(
          get: { Double(length) },
          set: { length = Int($0.rounded()) }
        ),
        in: Double(AppConstants.Password.minLength)...Double(AppConstants.Password.maxLength)
      )
    }
  }

  private var charsetToggles: some View {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
      toggleRow("Lowercase (a-z)", isOn: $useLowercase)
      toggleRow("Uppercase (A-Z)", isOn: $useUppercase)
      toggleRow("Digits (0-9)", isOn: $useDigits)
      toggleRow("Symbols (!@#$)", isOn: $useSymbols)
      toggleRow("Exclude Ambiguous", isOn: $excludeAmbiguous)
    }
    .toggleStyle(.switch)
  }

  private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
    HStack {
      Text(title)
      Spacer()
      Toggle("", isOn: isOn).labelsHidden()
    }
  }

  @ViewBuilder
  private var emptyPoolHint: some View {
    if poolIsEmpty {
      Text("Select at least one character set")
        .appFont(.caption)
        .foregroundStyle(Theme.warning)
    }
  }

  private var regenerateButton: some View {
    Button(action: regenerate) {
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          RoundedRectangle(cornerRadius: Theme.Radius.large)
            .fill(accent.opacity(0.35))
          if let countdown {
            TimelineView(.periodic(from: countdown.start, by: countdown.stepDuration)) { context in
              progressBar(width: geo.size.width * countdown.remaining(at: context.date))
            }
          } else {
            progressBar(width: geo.size.width)
          }
          Label {
            Text("Regenerate")
          } icon: {
            Image(systemName: "arrow.clockwise")
          }
          .appFont(.headline)
          .foregroundStyle(.white)
          .frame(maxWidth: .infinity)
        }
      }
      .frame(height: 38)
    }
    .buttonStyle(.plain)
    .disabled(poolIsEmpty)
  }

  private func progressBar(width: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: Theme.Radius.large)
      .fill(accent)
      .frame(width: width)
  }

  private var strengthMeter: some View {
    let options = currentOptions
    let strength = PasswordGeneratorService.strength(for: options)
    let bits = PasswordGeneratorService.entropyBits(for: options)
    return HStack(spacing: 8) {
      ProgressView(value: min(bits, 100.0), total: 100.0)
        .tint(strength.color)
      Text("\(Int(bits.rounded())) bits")
        .appFont(.caption)
        .monospacedDigit()
        .foregroundStyle(Color.secondary)
      Text(strength.label)
        .appFont(.caption)
        .fontWeight(.semibold)
        .foregroundStyle(strength.color)
    }
  }

  /// Keeps the first and last 3 characters; short passwords are all dots.
  private func masked(_ value: String) -> String {
    guard !value.isEmpty else { return "" }
    if value.count <= 6 {
      return String(repeating: "•", count: value.count)
    }
    let middle = String(repeating: "•", count: value.count - 6)
    return "\(value.prefix(3))\(middle)\(value.suffix(3))"
  }

  // MARK: - Actions

  private func regenerate() {
    password = PasswordGeneratorService.generate(options: currentOptions)
    armAutoRegen()
  }

  /// Starts or restarts the countdown. Always disarms any previous timer first
  /// so disabling all character sets or hiding the window never leaves one running.
  private func armAutoRegen() {
    disarmAutoRegen()
    guard autoRegenEnabled, !poolIsEmpty, isHostVisible else { return }

    countdown = RegenCountdown(start: Date(), interval: autoRegenInterval)
    autoRegenTimer.schedule(after: .seconds(autoRegenInterval)) {
      regenerate()
    }
  }

  private func disarmAutoRegen() {
    autoRegenTimer.cancel()
    countdown = nil
  }

  private func copyPassword() {
    guard !password.isEmpty else { return }
    clipboardManager.copyGeneratedPassword(password)
    onCopied()
  }
}
