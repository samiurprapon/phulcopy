/*
 SidebarComponents.swift
 Phulcopy

 Shared building blocks for the icon-rail layout used by MainView and SettingsView.
*/

import AppKit
import SwiftUI

enum SidebarLayout {
	static let railWidth: CGFloat = 52
	static let headerHeight: CGFloat = 52
}

/// Vertical icon rail: `top` items, then `bottom` items pinned to the bottom edge.
struct SidebarRail<Top: View, Bottom: View>: View {
	@ViewBuilder var top: Top
	@ViewBuilder var bottom: Bottom

	@Environment(\.themeAccent) private var accent

	var body: some View {
		VStack(spacing: 6) {
			top
			Spacer()
			bottom
		}
		.padding(.top, 12)
		.padding(.bottom, 10)
		.frame(width: SidebarLayout.railWidth)
		.frame(maxHeight: .infinity)
		// Accent wash over the content background ties the rail to the theme.
		.background(accent.opacity(0.07))
		.background(Theme.contentBackground)
	}
}

/// Square icon button for the rail; the title shows as a tooltip.
struct SidebarButton: View {
	let systemImage: String
	let title: String
	var isSelected = false
	let action: () -> Void

	@State private var isHovered = false
	@Environment(\.themeAccent) private var accent

	var body: some View {
		Button(action: action) {
			Image(systemName: systemImage)
				.appFont(.title3).fontWeight(isSelected ? .semibold : .regular)
				.foregroundStyle(isSelected ? accent : (isHovered ? .primary : .secondary))
				.frame(width: 36, height: 36)
				.background(
					RoundedRectangle(cornerRadius: Theme.Radius.large)
						.fill(isSelected ? accent.opacity(0.18) : (isHovered ? Theme.hoverFill : Color.clear))
				)
				// Leading pill marks the selection; sits in the rail's 8pt gutter.
				.overlay(alignment: .leading) {
					Capsule()
						.fill(accent)
						.frame(width: 3, height: isSelected ? 18 : 0)
						.offset(x: -8)
						.opacity(isSelected ? 1 : 0)
				}
				.animation(.easeOut(duration: 0.15), value: isSelected)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.onHover { isHovered = $0 }
		.help(title)
		.accessibilityLabel(title)
	}
}

/// Short separator between rail groups.
struct SidebarDivider: View {
	var body: some View {
		Divider()
			.frame(width: 28)
			.padding(.vertical, 4)
	}
}

/// Title + optional subtitle on the leading edge, `actions` on the trailing edge.
struct PaneHeader<Actions: View>: View {
	let title: String
	var subtitle: String?
	@ViewBuilder var actions: Actions

	var body: some View {
		HStack(spacing: 10) {
			VStack(alignment: .leading, spacing: 1) {
				Text(title)
					.appFont(.headline)
				if let subtitle {
					Text(subtitle)
						.appFont(.caption)
						.foregroundStyle(Color.secondary)
				}
			}
			Spacer()
			actions
		}
		.padding(.horizontal, 16)
		.frame(height: SidebarLayout.headerHeight)
	}
}
