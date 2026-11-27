/*
 Theme.swift
 Phulcopy

 Design tokens (accent, surfaces, semantic colors, radii) and shared view styles.
*/

import AppKit
import SwiftUI

// MARK: - Appearance

/// Light/dark override applied app-wide via `NSApp.appearance`.
enum AppearanceMode: String, CaseIterable, Identifiable {
	case system, light, dark

	var id: String { rawValue }

	var title: String {
		switch self {
		case .system: "System"
		case .light: "Light"
		case .dark: "Dark"
		}
	}

	/// nil follows the system setting.
	var nsAppearance: NSAppearance? {
		switch self {
		case .system: nil
		case .light: NSAppearance(named: .aqua)
		case .dark: NSAppearance(named: .darkAqua)
		}
	}

	static var current: AppearanceMode {
		let raw = UserDefaults.standard.string(forKey: AppConstants.UserDefaultsKeys.appearanceMode) ?? ""
		return AppearanceMode(rawValue: raw) ?? .system
	}
}

// MARK: - Accent

/* App accent presets. Applied with `.tint` plus the `themeAccent` environment
   value rather than the asset catalog's AccentColor alone, because macOS lets
   the user's System Settings accent override an app's asset accent — the
   brand Leaf green would otherwise only show for "Multicolor" users. */
enum AccentTheme: String, CaseIterable, Identifiable {
	case leaf, ocean, sunset, berry, graphite, system

	var id: String { rawValue }

	var title: String {
		switch self {
		case .leaf: "Leaf"
		case .ocean: "Ocean"
		case .sunset: "Sunset"
		case .berry: "Berry"
		case .graphite: "Graphite"
		case .system: "System"
		}
	}

	/// Light variants keep ≥ 3:1 contrast with white button labels; dark
	/// variants are lifted so they stay legible on dark surfaces.
	var color: Color {
		switch self {
		case .leaf: Theme.dynamic(light: 0x3B8A3F, dark: 0x5BB462)
		case .ocean: Theme.dynamic(light: 0x1F6FD1, dark: 0x4B9AF0)
		case .sunset: Theme.dynamic(light: 0xC8562A, dark: 0xF0874B)
		case .berry: Theme.dynamic(light: 0xB3346B, dark: 0xE2639C)
		case .graphite: Theme.dynamic(light: 0x5B6068, dark: 0x9EA4AC)
		case .system: Color(nsColor: .controlAccentColor)
		}
	}
}

private struct ThemeAccentKey: EnvironmentKey {
	static let defaultValue: Color = AccentTheme.leaf.color
}

extension EnvironmentValues {
	/// Current accent as a concrete `Color` — use where a `Color` value is
	/// needed (opacity mixes, ternaries); controls pick it up via `.tint`.
	var themeAccent: Color {
		get { self[ThemeAccentKey.self] }
		set { self[ThemeAccentKey.self] = newValue }
	}
}

// MARK: - Tokens

enum Theme {
	enum Radius {
		static let small: CGFloat = 4
		static let medium: CGFloat = 6
		static let large: CGFloat = 8
		static let xLarge: CGFloat = 12
	}

	// Surfaces — layered: content background < card < input.
	static let contentBackground = Color(nsColor: .windowBackgroundColor)
	static let cardBackground = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.85, darkAlpha: 0.06)
	static let cardStroke = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.08)
	static let inputBackground = Color(nsColor: .textBackgroundColor)
	static let hoverFill = Color.primary.opacity(0.06)
	static let scrim = Color.black.opacity(0.35)

	// Semantic colors.
	static let success = Color(nsColor: .systemGreen)
	static let warning = Color(nsColor: .systemOrange)
	static let danger = Color(nsColor: .systemRed)
	static let favorite = Color(nsColor: .systemYellow)

	/// Row fill shared by list rows: selected > hovered > none.
	static func rowFill(accent: Color, isActive: Bool, isHovered: Bool) -> Color {
		if isActive { return accent.opacity(0.16) }
		if isHovered { return accent.opacity(0.08) }
		return .clear
	}

	/// Appearance-aware sRGB color from hex literals.
	static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
		Color(nsColor: NSColor(name: nil) { appearance in
			let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
			return NSColor(hex: isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
		})
	}
}

private extension NSColor {
	convenience init(hex: UInt32, alpha: CGFloat) {
		self.init(
			srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
			green: CGFloat((hex >> 8) & 0xFF) / 255,
			blue: CGFloat(hex & 0xFF) / 255,
			alpha: alpha
		)
	}
}

// MARK: - View Styles

private struct CardModifier: ViewModifier {
	var radius: CGFloat

	func body(content: Content) -> some View {
		content
			.background(RoundedRectangle(cornerRadius: radius).fill(Theme.cardBackground))
			.overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.cardStroke, lineWidth: 0.5))
	}
}

/// Injects the chosen accent at the root of a view tree.
private struct ThemedRootModifier: ViewModifier {
	@AppStorage(AppConstants.UserDefaultsKeys.accentTheme) private var accentTheme: AccentTheme = .leaf

	func body(content: Content) -> some View {
		content
			.environment(\.themeAccent, accentTheme.color)
			.tint(accentTheme.color)
	}
}

extension View {
	/// Raised surface with a hairline border — the standard container for settings rows and panels.
	func themedCard(radius: CGFloat = Theme.Radius.large) -> some View {
		modifier(CardModifier(radius: radius))
	}

	/// Apply once at each hosting root.
	func themedRoot() -> some View {
		modifier(ThemedRootModifier())
	}
}
