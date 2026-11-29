/*
	AppFont.swift
	Phulcopy

	Settings-driven font: family + size + autoscale, applied app-wide via `.appFont(role:)`.
*/

import AppKit
import SwiftUI

/// Text roles with macOS-tuned base sizes (1.0 scale matches the previous
/// fixed look). `.headline` is the only one with intrinsic weight (semibold).
nonisolated enum AppFontRole {
	case largeTitle, title2, title3, headline, body, subheadline
	case footnote, caption, caption2, meta, readout, iconButton, iconOverlay

	var baseSize: CGFloat {
		switch self {
		case .largeTitle: 26
		case .title2: 20
		case .title3: 17
		case .headline: 13
		case .body: 13
		case .subheadline: 12
		case .footnote: 11
		case .caption: 11
		case .caption2: 10
		case .meta: 11
		case .readout: 19
		case .iconButton: 14
		case .iconOverlay: 44
		}
	}

	var weight: Font.Weight? {
		switch self {
		case .headline: .semibold
		default: nil
		}
	}
}

nonisolated enum AppFont {
	/// Alphabetized font families for the Settings picker.
	static func availableFamilies() -> [String] {
		NSFontManager.shared.availableFontFamilies.sorted()
	}

	/// Base size × scale factor, in the chosen family. An explicit `design`
	/// always uses the system font: codes and passwords must stay monospaced
	/// whatever family is picked.
	static func resolved(baseSize: CGFloat, family: String, manualSize: Int,
						 autoScale: Bool, popoverWidth: Int, popoverHeight: Int,
						 design: Font.Design?, weight: Font.Weight?) -> Font {
		let content = AppConstants.UI.contentFontSize(autoScale: autoScale, manualSize: manualSize,
													  popoverWidth: popoverWidth, popoverHeight: popoverHeight)
		let scale = content / CGFloat(AppConstants.UI.defaultFontSize)
		let size = (baseSize * scale).rounded()
		let isSystem = family.isEmpty || family == AppConstants.UI.systemFontFamily
		let font: Font = isSystem || design != nil
			? .system(size: size, design: design ?? .default)
			: .custom(family, size: size)
		return weight.map { font.weight($0) } ?? font
	}
}

/// Reads the font settings once so every `.appFont(...)` site stays in sync
/// without duplicating @AppStorage per view.
private struct AppFontModifier: ViewModifier {
	let role: AppFontRole
	var design: Font.Design? = nil

	@AppStorage(AppConstants.UserDefaultsKeys.fontFamily) private var fontFamily: String = AppConstants.UI.systemFontFamily
	@AppStorage(AppConstants.UserDefaultsKeys.fontSize) private var fontSize: Int = AppConstants.UI.defaultFontSize
	@AppStorage(AppConstants.UserDefaultsKeys.autoScaleFont) private var autoScaleFont: Bool = false
	@AppStorage(AppConstants.UserDefaultsKeys.popoverWidth) private var popoverWidth: Int = AppConstants.UI.defaultPopoverWidth
	@AppStorage(AppConstants.UserDefaultsKeys.popoverHeight) private var popoverHeight: Int = AppConstants.UI.defaultPopoverHeight

	func body(content: Content) -> some View {
		let font = AppFont.resolved(baseSize: role.baseSize, family: fontFamily,
									manualSize: fontSize, autoScale: autoScaleFont,
									popoverWidth: popoverWidth, popoverHeight: popoverHeight,
									design: design, weight: role.weight)
		// Weight lives in the font: a `.fontWeight` here would override the
		// call site's own `.fontWeight(...)`.
		return content.font(font)
	}
}

extension View {
	/// Applies the app font for `role`. `design` opts out of the chosen family.
	func appFont(_ role: AppFontRole, design: Font.Design? = nil) -> some View {
		modifier(AppFontModifier(role: role, design: design))
	}
}
