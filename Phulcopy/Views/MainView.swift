/*
 MainView.swift
 Phulcopy

 Created by Samiur Prapon on 31/5/25.
*/

import AppKit
import Foundation
import SwiftUI

struct MainView: View {
    @Environment(ClipboardManager.self) private var clipboardManager
    @Environment(VaultManager.self) private var vaultManager
    @State private var selectedTab = 0
    @State private var showingSettings = false
    @AppStorage(AppConstants.UserDefaultsKeys.displayClippings) private var displayClippings: Int = AppConstants.Clipboard.defaultDisplayLimit
    @AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
    @AppStorage(AppConstants.UserDefaultsKeys.copiedMessageDuration) private var copiedMessageDuration: Double = AppConstants.Password.defaultCopiedMessageDuration
    @AppStorage(AppConstants.UserDefaultsKeys.closePopoverAfterCopy) private var closePopoverAfterCopy: Bool = false
    @State private var showCopiedMessage: Bool = false
    // Per-tab search queries — the single search bar is routed to the active
    // tab's store so Clipboard and Favorites keep independent queries.
    @State private var clipboardSearchText: String = ""
    @State private var favoritesSearchText: String = ""
    // Rows rendered so far; grows by loadChunkSize as the sentinel row
    // (bottom of the LazyVStack) scrolls into view. Never shrinks —
    // it's just a prefix cap over an already-lazy stack.
    @State private var visibleCount = AppConstants.Clipboard.loadChunkSize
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
    }

    // MARK: - Layout

    private var mainClipboardView: some View {
        VStack(spacing: 0) {
            HStack {
                Image("Phulcopy")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .background(Color(NSColor.controlBackgroundColor))
                    .frame(width: 24, height: 24)
                    .font(.title2)

                Text("Phulcopy")
                    .font(.headline)
                    .fontWeight(.semibold)

                Spacer()

                Button {
                    privateMode.toggle()
                } label: {
                    Image(systemName: privateMode ? "eye.slash" : "eye")
                        .font(.title3)
                        .foregroundColor(privateMode ? .orange : .secondary)
                }
                .buttonStyle(.borderless)
                .help(privateMode ? "Private Mode is ON — copies are not being captured" : "Private Mode is OFF")

                Button(action: {
                    showingSettings = true
                }) {
                    Image(systemName: "gear")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
                .help("Preferences")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(NSColor.controlBackgroundColor))

            Picker("", selection: $selectedTab) {
                Text("Clipboard").tag(0)
                Text("Generate").tag(1)
                Text("Favorites").tag(2)
                Text("Vault").tag(3)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            // Search bar (hidden on the Generate and Vault tabs)
            if selectedTab != 1 && selectedTab != 3 {
                searchBar
            }

            Group {
                switch selectedTab {
                case 0:
                    clipboardTab
                case 1:
                    passwordGeneratorTab
                case 2:
                    favoritesTab
                case 3:
                    vaultTab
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

            HStack(spacing: 12) {
                if selectedTab == 3 && vaultManager.isVaultUnlocked {
                    // Vault tab controls - only show when unlocked
                    Button(action: {
                        vaultManager.lockVault()
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.shield.fill")
                            Text("Lock Vault")
                        }
                    }
                    .buttonStyle(.bordered)
                    .help("Lock the vault")
                } else if selectedTab != 3 {
                    // Clipboard and Favorites tabs
                    Button("Clear") {
                        clipboardManager.clearClipboard()
                    }
                    .buttonStyle(.bordered)
                    .help("Clear clipboard history (favorites will be preserved)")
                }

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

    // MARK: - Search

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
    /// The visible-count chunk keeps first render cheap; it grows on scroll.
    private var filteredClipboardItems: [ClipboardItem] {
        fuzzyFilter(clipboardManager.clipboardItems, query: clipboardSearchText, limit: min(displayClippings, visibleCount))
    }

    /// Favorite items after fuzzy filtering, chunked on scroll like the
    /// clipboard list (no upper cap — `Int.max` sentinel cap).
    private var filteredFavoriteItems: [ClipboardItem] {
        fuzzyFilter(clipboardManager.favoriteItems, query: favoritesSearchText, limit: visibleCount)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
            TextField("Search clippings", text: activeSearchBinding)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .autocorrectionDisabled()
                .focused($searchFocused)
                .focusEffectDisabled()
            if !searchText.isEmpty {
                Button {
                    activeSearchBinding.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .frame(minWidth: 22, minHeight: 22)
                }
                .buttonStyle(.borderless)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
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
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text("No matches for \"\(term)\"")
                .font(.headline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Text("Try a different search term")
                .font(.subheadline)
                .foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    // MARK: - Tabs

    private var clipboardTab: some View {
        itemTab(
            source: clipboardManager.clipboardItems,
            filtered: filteredClipboardItems,
            cap: displayClippings,
            emptyIcon: "clipboard",
            emptyTitle: "No clipboard items yet",
            emptyHint: "Copy something to get started"
        )
    }

    private var favoritesTab: some View {
        itemTab(
            source: clipboardManager.favoriteItems,
            filtered: filteredFavoriteItems,
            cap: .max,
            emptyIcon: "star",
            emptyTitle: "No favorites yet",
            emptyHint: "Star items from clipboard to add them here"
        )
    }

    /// Shared list for the Clipboard and Favorites tabs: empty-source state,
    /// no-search-match state, then the filtered rows. Rows render in
    /// `visibleCount` chunks; the sentinel below the ForEach grows the chunk
    /// as it scrolls in, until `cap` is reached.
    private func itemTab(
        source: [ClipboardItem],
        filtered: [ClipboardItem],
        cap: Int,
        emptyIcon: String,
        emptyTitle: String,
        emptyHint: String
    ) -> some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                if source.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: emptyIcon)
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text(emptyTitle)
                            .font(.headline)
                            .foregroundColor(.secondary)
                        Text(emptyHint)
                            .font(.subheadline)
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(40)
                } else if filtered.isEmpty {
                    emptySearchState()
                } else {
                    ForEach(
                        Array(filtered.enumerated()),
                        id: \.element.id
                    ) { index, item in
                        ClipboardItemRow(
                            item: item,
                            index: index,
                            isActive: clipboardManager.activeItemId == item.id
                        )
                        .equatable()
                    }

                    // Sentinel: materializes only when lazily scrolled near.
                    // Self-correcting — if a bump yields no more matches,
                    // filtered.count < visibleCount next pass and this hides.
                    if filtered.count == visibleCount && visibleCount < cap {
                        Color.clear
                            .frame(height: 1)
                            .onAppear { visibleCount += AppConstants.Clipboard.loadChunkSize }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
    }

    private var vaultTab: some View {
        VaultTabView()
    }

    private var passwordGeneratorTab: some View {
        PasswordGeneratorView(onCopied: handleCopied)
    }

    // MARK: - Copied Overlay

    private var copiedOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 48))
                    .foregroundColor(.green)
                Text("Password Copied")
                    .font(.headline)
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
