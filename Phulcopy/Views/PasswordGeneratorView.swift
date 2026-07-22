//
//  PasswordGeneratorView.swift
//  Phulcopy
//
//  Generates cryptographically secure passwords and copies them to Favorites.
//

import SwiftUI

struct PasswordGeneratorView: View {
	@EnvironmentObject var clipboardManager: ClipboardManager

	@AppStorage(AppConstants.UserDefaultsKeys.passwordLength) private var length: Int = AppConstants.Password.defaultLength
	@AppStorage(AppConstants.UserDefaultsKeys.passwordUseLowercase) private var useLowercase: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.passwordUseUppercase) private var useUppercase: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.passwordUseDigits) private var useDigits: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.passwordUseSymbols) private var useSymbols: Bool = true
	@AppStorage(AppConstants.UserDefaultsKeys.passwordExcludeAmbiguous) private var excludeAmbiguous: Bool = true

	@State private var password: String = ""
	@State private var copied: Bool = false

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

	var body: some View {
		ScrollView {
			content
				.padding(16)
		}
		.onAppear { regenerate() }
		.onChange(of: length) { _, _ in regenerate() }
		.onChange(of: useLowercase) { _, _ in regenerate() }
		.onChange(of: useUppercase) { _, _ in regenerate() }
		.onChange(of: useDigits) { _, _ in regenerate() }
		.onChange(of: useSymbols) { _, _ in regenerate() }
		.onChange(of: excludeAmbiguous) { _, _ in regenerate() }
	}

	@ViewBuilder
	private var content: some View {
		VStack(alignment: .leading, spacing: 16) {
			readoutSection
			lengthSection
			charsetToggles
			emptyPoolHint
			copyButton
			Spacer(minLength: 0)
		}
	}

	private var readoutSection: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack(alignment: .center, spacing: 12) {
				Text(password.isEmpty ? "—" : password)
					.font(.system(.title3, design: .monospaced))
					.lineLimit(1)
					.minimumScaleFactor(0.5)
					.frame(maxWidth: .infinity, alignment: .leading)
					.textSelection(.enabled)
					.foregroundColor(.primary)

				Button(action: regenerate) {
					Image(systemName: "arrow.clockwise")
						.font(.title3)
				}
				.buttonStyle(.borderless)
				.help("Generate a new password")
				.disabled(poolIsEmpty)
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
		VStack(alignment: .leading, spacing: 4) {
			Toggle("Lowercase (a-z)", isOn: $useLowercase)
			Toggle("Uppercase (A-Z)", isOn: $useUppercase)
			Toggle("Digits (0-9)", isOn: $useDigits)
			Toggle("Symbols (!@#$)", isOn: $useSymbols)
			Toggle("Exclude Ambiguous", isOn: $excludeAmbiguous)
		}
		.toggleStyle(.switch)
	}

	@ViewBuilder
	private var emptyPoolHint: some View {
		if poolIsEmpty {
			Text("Select at least one character set")
				.font(.caption)
				.foregroundColor(.orange)
		}
	}

	private var copyButton: some View {
		Button(action: copyPassword) {
			Label {
				Text(copied ? "Copied" : "Copy")
			} icon: {
				Image(systemName: copied ? "checkmark" : "doc.on.doc")
			}
			.frame(maxWidth: .infinity)
		}
		.buttonStyle(.borderedProminent)
		.controlSize(.large)
		.disabled(password.isEmpty)
	}

	private var strengthMeter: some View {
		let strength = PasswordGeneratorService.strength(for: currentOptions)
		let bits = PasswordGeneratorService.entropyBits(for: currentOptions)
		return HStack(spacing: 8) {
			ProgressView(value: min(bits, 100.0), total: 100.0)
				.tint(strength.color)
			Text("\(Int(bits.rounded())) bits")
				.font(.caption)
				.monospacedDigit()
				.foregroundColor(.secondary)
			Text(strength.label)
				.font(.caption)
				.fontWeight(.semibold)
				.foregroundColor(strength.color)
		}
	}

	private func regenerate() {
		password = PasswordGeneratorService.generate(options: currentOptions)
	}

	private func copyPassword() {
		guard !password.isEmpty else { return }
		clipboardManager.copyGeneratedPassword(password)
		copied = true
		DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
	}
}
