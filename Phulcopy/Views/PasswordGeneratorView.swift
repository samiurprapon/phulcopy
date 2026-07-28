//
//  PasswordGeneratorView.swift
//  Phulcopy
//
//  Generates cryptographically secure passwords and copies them to Favorites.
//

import SwiftUI

struct PasswordGeneratorView: View {
	var onCopied: () -> Void

	@Environment(ClipboardManager.self) private var clipboardManager

	@AppStorage(AppConstants.UserDefaultsKeys.passwordLength) private var length: Int = AppConstants.Password.defaultLength
	@AppStorage(AppConstants.UserDefaultsKeys.passwordUseLowercase) private var useLowercase: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.passwordUseUppercase) private var useUppercase: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.passwordUseDigits) private var useDigits: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.passwordUseSymbols) private var useSymbols: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.passwordExcludeAmbiguous) private var excludeAmbiguous: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.passwordMaskedByDefault) private var passwordMaskedByDefault: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.autoRegenerateEnabled) private var autoRegenerateEnabled: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.autoRegenerateInterval) private var autoRegenerateInterval: Double = AppConstants.Password.defaultAutoRegenInterval
	@AppStorage(AppConstants.UserDefaultsKeys.fontSize) private var fontSize: Int = AppConstants.UI.defaultFontSize
	@AppStorage(AppConstants.UserDefaultsKeys.autoScaleFont) private var autoScaleFont: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.popoverWidth) private var popoverWidth: Int = AppConstants.UI.defaultPopoverWidth
	@AppStorage(AppConstants.UserDefaultsKeys.popoverHeight) private var popoverHeight: Int = AppConstants.UI.defaultPopoverHeight

	@State private var password: String = ""
	@State private var isMasked: Bool = false
	@State private var autoRegenProgress: Double = 1.0
	@State private var autoRegenToken: Int = 0
	@State private var isPopoverVisible: Bool = true

	init(onCopied: @escaping () -> Void) {
		self.onCopied = onCopied
	}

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

	/// Password readout font (content + 6, monospaced).
	private var readoutFont: Font {
		let s = AppConstants.UI.contentFontSize(autoScale: autoScaleFont, manualSize: fontSize,
		                                        popoverWidth: popoverWidth, popoverHeight: popoverHeight)
		return .system(size: AppConstants.UI.readoutFontSize(contentSize: s), design: .monospaced)
	}

	/// Meta font (strength bits/label).
	private var metaFont: Font {
		let s = AppConstants.UI.contentFontSize(autoScale: autoScaleFont, manualSize: fontSize,
		                                        popoverWidth: popoverWidth, popoverHeight: popoverHeight)
		return .system(size: AppConstants.UI.metaFontSize(contentSize: s))
	}

	var body: some View {
		ScrollView {
			content
				.padding(16)
		}
		.onAppear {
			isMasked = passwordMaskedByDefault
			isPopoverVisible = true
			regenerate()
		}
		.onDisappear {
			disarmAutoRegen()
		}
		.onReceive(NotificationCenter.default.publisher(for: AppConstants.Notifications.popoverVisibilityChanged)) { note in
			isPopoverVisible = (note.userInfo?[AppConstants.Notifications.popoverVisibleUserInfoKey] as? Bool) ?? false
			if isPopoverVisible {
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
		.onChange(of: autoRegenerateEnabled) { _, enabled in
			if enabled {
				armAutoRegen()
			} else {
				disarmAutoRegen()
			}
		}
		.onChange(of: autoRegenerateInterval) { _, _ in
			if autoRegenerateEnabled { armAutoRegen() }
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

	private var readoutSection: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack(alignment: .center, spacing: 12) {
				Text(displayedPassword.isEmpty ? "—" : displayedPassword)
					.font(readoutFont)
					.lineLimit(1)
					.minimumScaleFactor(0.5)
					.frame(maxWidth: .infinity, alignment: .leading)
					.textSelection(.enabled)
					.foregroundColor(.primary)

				Button {
					isMasked.toggle()
				} label: {
					Image(systemName: isMasked ? "eye.slash" : "eye")
						.font(.title3)
				}
				.buttonStyle(.borderless)
				.help(isMasked ? "Reveal password" : "Hide password")

				Button(action: copyPassword) {
					Image(systemName: "doc.on.doc")
						.font(.title3)
				}
				.buttonStyle(.borderedProminent)
				.controlSize(.small)
				.help("Copy and save to Favorites")
				.disabled(password.isEmpty)
			}

			strengthMeter
		}
		.padding(12)
		.background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.controlBackgroundColor)))
	}

	private var lengthSection: some View {
		VStack(spacing: 6) {
			HStack {
				Text("Length")
				Spacer()
				Text("\(length)")
					.monospacedDigit()
					.foregroundColor(.secondary)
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

	/// Label on the leading edge, switch knob flush to the trailing edge.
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
				.font(.caption)
				.foregroundColor(.orange)
		}
	}

	private var regenerateButton: some View {
		Button(action: regenerate) {
			GeometryReader { geo in
				ZStack(alignment: .leading) {
					// Track (elapsed region)
					RoundedRectangle(cornerRadius: 8)
						.fill(Color.accentColor.opacity(0.3))
					// Remaining-time fill (depletes 100% → 0%)
					RoundedRectangle(cornerRadius: 8)
						.fill(Color.accentColor)
						.frame(width: geo.size.width * effectiveProgress)
					// Label
					Label {
						Text("Regenerate")
					} icon: {
						Image(systemName: "arrow.clockwise")
					}
					.font(.headline)
					.foregroundColor(.white)
					.frame(maxWidth: .infinity)
				}
			}
			.frame(height: 38)
		}
		.buttonStyle(.plain)
		.disabled(poolIsEmpty)
	}

	/// Full fill when auto-regenerate is off; depleting fill when on.
	private var effectiveProgress: Double {
		autoRegenerateEnabled ? autoRegenProgress : 1.0
	}

	private var strengthMeter: some View {
		let options = currentOptions
		let strength = PasswordGeneratorService.strength(for: options)
		let bits = PasswordGeneratorService.entropyBits(for: options)
		return HStack(spacing: 8) {
			ProgressView(value: min(bits, 100.0), total: 100.0)
				.tint(strength.color)
			Text("\(Int(bits.rounded())) bits")
				.font(metaFont)
				.monospacedDigit()
				.foregroundColor(.secondary)
			Text(strength.label)
				.font(metaFont)
				.fontWeight(.semibold)
				.foregroundColor(strength.color)
		}
	}

	/// Returns the password masked as first-3 + dots + last-3 (all dots when short).
	private func masked(_ value: String) -> String {
		guard !value.isEmpty else { return "" }
		if value.count <= 6 {
			return String(repeating: "•", count: value.count)
		}
		let middle = String(repeating: "•", count: value.count - 6)
		return "\(value.prefix(3))\(middle)\(value.suffix(3))"
	}

	private func regenerate() {
		password = PasswordGeneratorService.generate(options: currentOptions)
		armAutoRegen()
	}

	/// Arms (or re-arms) the auto-regenerate cycle: resets the bar to full,
	/// animates it down to empty over the interval, and schedules a regenerate
	/// when it reaches zero. Stale cycles self-invalidate via `autoRegenToken`.
	private func armAutoRegen() {
		guard autoRegenerateEnabled, !poolIsEmpty, isPopoverVisible else { return }

		autoRegenProgress = 1.0
		let interval = autoRegenerateInterval

		DispatchQueue.main.async {
			withAnimation(.linear(duration: interval)) {
				autoRegenProgress = 0.0
			}
		}

		autoRegenToken += 1
		let token = autoRegenToken
		DispatchQueue.main.asyncAfter(deadline: .now() + interval) {
			guard token == autoRegenToken else { return }
			regenerate()
		}
	}

	/// Invalidates any pending auto-regenerate cycle (stale-token guard in the
	/// queued closure stops it from firing). Called when the popover closes or
	/// the Generate tab is left, so passwords are not regenerated in the background.
	private func disarmAutoRegen() {
		autoRegenToken += 1
	}

	private func copyPassword() {
		guard !password.isEmpty else { return }
		clipboardManager.copyGeneratedPassword(password)
		onCopied()
	}
}
