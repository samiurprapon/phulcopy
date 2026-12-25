/*
 Theme.swift
 Phulcopy

 Design tokens (accent, surfaces, semantic colors, radii) and shared view styles.
*/

import AppKit
import SwiftUI

// MARK: - Appearance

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

  /// `nil` follows the system setting.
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

/// Applied in code, because the accent color chosen in System Settings overrides
/// the asset catalog's `AccentColor`.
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

  /// Light variants need at least 3:1 contrast with white button labels.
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

extension EnvironmentValues {
  /// For places that need a `Color`; controls already get the accent from `.tint`.
  @Entry var themeAccent: Color = AccentTheme.leaf.color
}

// MARK: - Tokens

enum Theme {
  enum Radius {
    static let small: CGFloat = 4
    static let medium: CGFloat = 6
    static let large: CGFloat = 8
    static let xLarge: CGFloat = 12
  }

  // Surfaces, from back to front.
  static let contentBackground = Color(nsColor: .windowBackgroundColor)
  static let cardBackground = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.85, darkAlpha: 0.06)
  static let cardStroke = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.08)
  static let inputBackground = Color(nsColor: .textBackgroundColor)
  static let hoverFill = Color.primary.opacity(0.06)
  static let scrim = Color.black.opacity(0.35)

  static let success = Color(nsColor: .systemGreen)
  static let warning = Color(nsColor: .systemOrange)
  static let danger = Color(nsColor: .systemRed)
  static let favorite = Color(nsColor: .systemYellow)

  static func rowFill(accent: Color, isActive: Bool, isHovered: Bool) -> Color {
    if isActive { return accent.opacity(0.16) }
    if isHovered { return accent.opacity(0.08) }
    return .clear
  }

  static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return NSColor(hex: isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
      })
  }
}

extension NSColor {
  fileprivate convenience init(hex: UInt32, alpha: CGFloat) {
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

private struct ThemedRootModifier: ViewModifier {
  @AppStorage(AppConstants.UserDefaultsKeys.accentTheme) private var accentTheme: AccentTheme = .leaf

  func body(content: Content) -> some View {
    content
      .environment(\.themeAccent, accentTheme.color)
      .tint(accentTheme.color)
  }
}

extension View {
  func themedCard(radius: CGFloat = Theme.Radius.large) -> some View {
    modifier(CardModifier(radius: radius))
  }

  /// Apply once at each hosting root.
  func themedRoot() -> some View {
    modifier(ThemedRootModifier())
  }
}
