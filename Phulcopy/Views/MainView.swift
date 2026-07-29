//
//  MainView.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//

import AppKit
import Foundation
import SwiftUI

struct MainView: View {
    @Environment(ClipboardManager.self) private var clipboardManager
    @State private var selectedTab = 0
    @State private var showingSettings = false
    @AppStorage("displayClippings") private var displayClippings: Int = 50
    @AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
    @AppStorage(AppConstants.UserDefaultsKeys.copiedMessageDuration) private var copiedMessageDuration: Double = AppConstants.Password.defaultCopiedMessageDuration
    @AppStorage(AppConstants.UserDefaultsKeys.closePopoverAfterCopy) private var closePopoverAfterCopy: Bool = false
    @AppStorage(AppConstants.UserDefaultsKeys.popoverWidth) private var popoverWidth: Int = AppConstants.UI.defaultPopoverWidth
    @AppStorage(AppConstants.UserDefaultsKeys.popoverHeight) private var popoverHeight: Int = AppConstants.UI.defaultPopoverHeight
    @AppStorage(AppConstants.UserDefaultsKeys.fontSize) private var fontSize: Int = AppConstants.UI.defaultFontSize
    @AppStorage(AppConstants.UserDefaultsKeys.autoScaleFont) private var autoScaleFont: Bool = false

    /// Text scale (1.0 at defaults) for sizing non-text elements like the search box.
    private var fontScale: CGFloat {
        let content = AppConstants.UI.contentFontSize(autoScale: autoScaleFont, manualSize: fontSize,
                                                      popoverWidth: popoverWidth, popoverHeight: popoverHeight)
        return content / CGFloat(AppConstants.UI.defaultFontSize)
    }

    /// Saved popover size clamped to its allowed range (fills the popover's content box).
    private var clampedPopoverFrame: CGSize {
        let w = min(max(popoverWidth, AppConstants.UI.minPopoverWidth), AppConstants.UI.maxPopoverWidth)
        let h = min(max(popoverHeight, AppConstants.UI.minPopoverHeight), AppConstants.UI.maxPopoverHeight)
        return CGSize(width: CGFloat(w), height: CGFloat(h))
    }
    @State private var showCopiedMessage: Bool = false
    // Per-tab search queries — the single search bar is routed to the active
    // tab's store so Clipboard and Favorites keep independent queries.
    @State private var clipboardSearchText: String = ""
    @State private var favoritesSearchText: String = ""
    // Controlled focus so the field never auto-grabs firstResponder when the
    // popover opens — it is focused only when the user clicks it.
    // (FocusState takes no initial value; Bool defaults to unfocused.)
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            if showingSettings {
                // Settings slides in from the trailing edge (nav push).
                SettingsView(showingSettings: $showingSettings)
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .trailing).combined(with: .opacity)
                    ))
            } else {
                // Home exits to leading on push, returns from leading on back.
                mainClipboardView
                    .transition(.asymmetric(
                        insertion: .move(edge: .leading).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            }

            // Full-screen "Password Copied" confirmation
            if showCopiedMessage {
                copiedOverlay
                    .transition(.opacity)
            }
        }
        // Drives both the gear (open) and SettingsView's back button (close).
        .animation(.easeInOut(duration: 0.25), value: showingSettings)
        // Fill the popover's content box; clamped at the read site to defend
        // against persisted out-of-range values.
        .frame(width: clampedPopoverFrame.width, height: clampedPopoverFrame.height)
    }

    private var mainClipboardView: some View {
        VStack(spacing: 0) {
            // Header with app icon and title
            HStack {
                Image("Phulcopy")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    // set background color to dark
                    .background(Color(NSColor.controlBackgroundColor))
                    .frame(width: 24, height: 24)
                    .appFont(.title2)

                Text("Phulcopy")
                    .appFont(.headline)
                    .fontWeight(.semibold)

                Spacer()

                // Private Mode quick toggle
                Button {
                    privateMode.toggle()
                } label: {
                    Image(systemName: privateMode ? "eye.slash" : "eye")
                        .appFont(.title3)
                        .foregroundColor(privateMode ? .orange : .secondary)
                }
                .buttonStyle(.borderless)
                .help(privateMode ? "Private Mode is ON — copies are not being captured" : "Private Mode is OFF")

                // Settings button
                Button(action: {
                    showingSettings = true
                }) {
                    Image(systemName: "gear")
                        .appFont(.title3)
                }
                .buttonStyle(.borderless)
                .help("Preferences")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(NSColor.controlBackgroundColor))

            // Tab Picker
            Picker("", selection: $selectedTab) {
                Text("Clipboard").tag(0)
                Text("Generate").tag(1)
                Text("Favorites").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            // Search bar (hidden on the Generate tab)
            if selectedTab != 1 {
                searchBar
            }

            // Content based on selected tab
            Group {
                switch selectedTab {
                case 0:
                    clipboardTab
                case 1:
                    passwordGeneratorTab
                case 2:
                    favoritesTab
                default:
                    EmptyView()
                }
            }
            // Tapping any list/control area below the search bar releases focus
            // from the field (simultaneous — does not block row buttons).
            .simultaneousGesture(
                TapGesture().onEnded { searchFocused = false }
            )

            Divider()

            // Bottom controls
            HStack(spacing: 12) {
                Button("Clear") {
                    clipboardManager.clearClipboard()
                }
                .buttonStyle(.bordered)
                .help("Clear clipboard history (favorites will be preserved)")

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.bordered)
                .help("Quit Phulcopy")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(NSColor.controlBackgroundColor))
            .simultaneousGesture(
                TapGesture().onEnded { searchFocused = false }
            )
        }
        .onChange(of: selectedTab) { _, _ in
            // Switching tabs unfocuses the search field; per-tab queries are preserved.
            searchFocused = false
        }
        .onReceive(NotificationCenter.default.publisher(for: AppConstants.Notifications.popoverVisibilityChanged)) { note in
            // The hosting controller is cached/reused across open-close cycles,
            // so reset focus whenever the popover re-shows — keeps the field
            // strictly click-to-focus even after a focused close.
            if let visible = note.userInfo?[AppConstants.Notifications.popoverVisibleUserInfoKey] as? Bool, visible {
                searchFocused = false
            }
        }
    }

    /// Active query for the currently visible searchable tab (Clipboard or Favorites).
    private var searchText: String {
        selectedTab == 2 ? favoritesSearchText : clipboardSearchText
    }

    /// What the single TextField binds to — writes go to the active tab's store.
    private var activeSearchBinding: Binding<String> {
        Binding(
            get: { searchText },
            set: { newValue in
                if selectedTab == 2 { favoritesSearchText = newValue }
                else { clipboardSearchText = newValue }
            }
        )
    }

    /// Clipboard items after fuzzy filtering. Cap applied AFTER filtering so the
    /// search sees every stored item, not just the first `displayClippings`.
    private var filteredClipboardItems: [ClipboardItem] {
        fuzzyFilter(clipboardManager.clipboardItems, query: clipboardSearchText, limit: displayClippings)
    }

    /// Favorite items after fuzzy filtering. Favorites were never capped; keep
    /// them uncapped in both modes.
    private var filteredFavoriteItems: [ClipboardItem] {
        fuzzyFilter(clipboardManager.favoriteItems, query: favoritesSearchText)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .appFont(.body)
                .foregroundColor(.secondary)
            TextField("Search clippings", text: activeSearchBinding)
                .textFieldStyle(.plain)
                .appFont(.body)
                .autocorrectionDisabled()
                .focused($searchFocused)
                .focusEffectDisabled()
            if !searchText.isEmpty {
                Button {
                    activeSearchBinding.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .appFont(.body)
                        .foregroundColor(.secondary)
                        .frame(minWidth: 22 * fontScale, minHeight: 22 * fontScale)
                }
                .buttonStyle(.borderless)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6 * fontScale)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(NSColor.controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    searchFocused ? Color.accentColor.opacity(0.65) : Color(NSColor.separatorColor),
                    lineWidth: searchFocused ? 1.5 : 0.5
                )
        )
        .onKeyPress(.escape) {
            searchFocused = false
            return .handled
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    /// Shown when the source list is non-empty but the query matched nothing.
    @ViewBuilder
    private func emptySearchState() -> some View {
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .appFont(.largeTitle)
                .foregroundColor(.secondary)
            Text("No matches for \"\(term)\"")
                .appFont(.headline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Text("Try a different search term")
                .appFont(.subheadline)
                .foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private var clipboardTab: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                if clipboardManager.clipboardItems.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clipboard")
                            .appFont(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("No clipboard items yet")
                            .appFont(.headline)
                            .foregroundColor(.secondary)
                        Text("Copy something to get started")
                            .appFont(.subheadline)
                            .foregroundColor(.primary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(40)
                } else if filteredClipboardItems.isEmpty {
                    emptySearchState()
                } else {
                    ForEach(
                        Array(filteredClipboardItems.enumerated()),
                        id: \.element.id
                    ) { index, item in
                        ClipboardItemRow(
                            item: item,
                            index: index,
                            isActive: clipboardManager.activeItemId == item.id
                        )
                        .equatable()
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
    }

    private var favoritesTab: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                if clipboardManager.favoriteItems.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "star")
                            .appFont(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("No favorites yet")
                            .appFont(.headline)
                            .foregroundColor(.secondary)
                        Text("Star items from clipboard to add them here")
                            .appFont(.subheadline)
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(40)
                } else if filteredFavoriteItems.isEmpty {
                    emptySearchState()
                } else {
                    ForEach(
                        Array(filteredFavoriteItems.enumerated()),
                        id: \.element.id
                    ) { index, item in
                        ClipboardItemRow(
                            item: item,
                            index: index,
                            isActive: clipboardManager.activeItemId == item.id
                        )
                        .equatable()
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
    }

    private var passwordGeneratorTab: some View {
        PasswordGeneratorView(onCopied: handleCopied)
    }

    private var copiedOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .appFont(.iconOverlay)
                    .foregroundColor(.green)
                Text("Password Copied")
                    .appFont(.headline)
                    .foregroundColor(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private func handleCopied() {
        let duration = copiedMessageDuration
        withAnimation { showCopiedMessage = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [closePopoverAfterCopy] in
            withAnimation { showCopiedMessage = false }
            if closePopoverAfterCopy {
                NotificationCenter.default.post(name: AppConstants.Notifications.dismissPopover, object: nil)
            }
        }
    }
}

//#Preview {
//	MainView()
//		.environmentObject(ClipboardManager())  // inject your shared or mock ClipboardManager
//}
