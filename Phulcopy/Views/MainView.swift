/*
 MainView.swift
 Phulcopy

 Created by Samiur Prapon on 31/5/25.
*/

import AppKit
import Foundation
import SwiftUI

/// Top-level sections, listed in rail order. Grouped as History (Clipboard,
/// Favorites) and Security (Generate, Authenticator).
enum MainTab: String, CaseIterable {
    case clipboard
    case favorites
    case generate
    case authenticator

    enum Group { case history, security }

    var group: Group {
        switch self {
        case .clipboard, .favorites: .history
        case .generate, .authenticator: .security
        }
    }

    var title: String {
        switch self {
        case .clipboard: "Clipboard"
        case .favorites: "Favorites"
        case .generate: "Generate"
        case .authenticator: "Authenticator"
        }
    }

    var icon: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .favorites: "star"
        case .generate: "key.horizontal"
        case .authenticator: "checkmark.shield"
        }
    }

    var selectedIcon: String {
        switch self {
        case .clipboard: "doc.on.clipboard.fill"
        case .favorites: "star.fill"
        case .generate: "key.horizontal.fill"
        case .authenticator: "checkmark.shield.fill"
        }
    }

    var isSearchable: Bool { self != .generate }

    var searchPrompt: String {
        self == .authenticator ? "Search accounts" : "Search clippings"
    }
}

/// Everything a clipping search depends on. Item contents never change, so ids
/// are enough.
private struct SearchKey: Equatable {
    let tab: MainTab
    let query: String
    let itemIds: [UUID]
}

/// Ids, not items: favorite state and deletions come from the live list even
/// when the results are a moment old.
private struct SearchMatches {
    let key: SearchKey
    let ids: [UUID]
}

struct MainView: View {
    @Environment(ClipboardManager.self) private var clipboardManager
    @Environment(TOTPStore.self) private var totpStore
    @Environment(UpdateService.self) private var updateService
    @Environment(\.themeAccent) private var accent
    @Environment(\.hostWindow) private var hostWindow
    @AppStorage(AppConstants.UserDefaultsKeys.selectedMainTab) private var selectedTab: MainTab = .clipboard
    @State private var showingSettings = false
    @AppStorage(AppConstants.UserDefaultsKeys.displayClippings) private var displayClippings: Int = AppConstants.Clipboard.defaultDisplayLimit
    @AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
    @AppStorage(AppConstants.UserDefaultsKeys.copiedMessageDuration) private var copiedMessageDuration: Double = AppConstants.Password.defaultCopiedMessageDuration
    @AppStorage(AppConstants.UserDefaultsKeys.closePopoverAfterCopy) private var closePopoverAfterCopy: Bool = false
    @State private var showCopiedMessage: Bool = false
    @State private var copiedMessage = "Password Copied"
    // Per-tab search queries — the single search bar is routed to the active
    // tab's store so each searchable tab keeps an independent query.
    @State private var clipboardSearchText: String = ""
    @State private var favoritesSearchText: String = ""
    @State private var totpSearchText: String = ""
    // Latest finished search per tab, shown until the next one finishes.
    @State private var searchMatches: [MainTab: SearchMatches] = [:]
    // The list was reset to its top while a search was still running.
    @State private var selectFirstWhenSearchLands = false
    @State private var showingTOTPAddForm = false
    // Rows rendered so far; grows by loadChunkSize as the sentinel row
    // (bottom of the LazyVStack) scrolls into view. Never shrinks —
    // it's just a prefix cap over an already-lazy stack.
    @State private var visibleCount = AppConstants.Clipboard.loadChunkSize
    @State private var keyboardSelectionId: UUID?
    // Bumped when the selection should be scrolled into view. Not tied to
    // keyboardSelectionId: clicking a row must not move the list.
    @State private var scrollRequest = 0
    // Hosts are created at first show, so a new view starts out visible.
    @State private var isHostVisible = true
    @State private var pasteAfterSelection = false
    // Controlled focus so the field never auto-grabs firstResponder when the
    // popover opens — it is focused only when the user clicks it.
    // (FocusState takes no initial value; Bool defaults to unfocused.)
    @FocusState private var searchFocused: Bool
    @FocusState private var keyboardNavigationFocused: Bool
    // Window + font customization (Settings > General). The frame fills the
    // popover's content box / shortcut window; clamped at read time to defend
    // against persisted out-of-range values.
    @AppStorage(AppConstants.UserDefaultsKeys.popoverWidth) private var popoverWidth: Int = AppConstants.UI.defaultPopoverWidth
    @AppStorage(AppConstants.UserDefaultsKeys.popoverHeight) private var popoverHeight: Int = AppConstants.UI.defaultPopoverHeight

    private var clampedFrame: CGSize {
        CGSize(
            width: min(max(popoverWidth, AppConstants.UI.minPopoverWidth), AppConstants.UI.maxPopoverWidth),
            height: min(max(popoverHeight, AppConstants.UI.minPopoverHeight), AppConstants.UI.maxPopoverHeight)
        )
    }

    var body: some View {
        ZStack {
            // Both screens share the same rail frame, so a cross-fade reads as
            // swapping the rail's contents; a slide would move the rail too.
            if showingSettings {
                SettingsView(showingSettings: $showingSettings)
                    .transition(.opacity)
            } else {
                homeView
                    .transition(.opacity)
            }

            // Full-screen copy confirmation
            if showCopiedMessage {
                copiedOverlay
                    .transition(.opacity)
            }
        }
        // Drives both the gear (open) and SettingsView's back button (close).
        .animation(.easeInOut(duration: 0.2), value: showingSettings)
        .frame(width: clampedFrame.width, height: clampedFrame.height)
        // On the root, not homeView: it must keep tracking paste mode while
        // Settings is on screen.
        .onReceive(NotificationCenter.default.publisher(for: AppConstants.Notifications.popoverVisibilityChanged)) { note in
            guard note.userInfo?[AppConstants.Notifications.hostWindowUserInfoKey] as? HostWindow == hostWindow else { return }
            // The hosting controller is cached/reused across open-close cycles,
            // so reset focus whenever the popover re-shows — keeps the field
            // strictly click-to-focus even after a focused close.
            if let visible = note.userInfo?[AppConstants.Notifications.popoverVisibleUserInfoKey] as? Bool, visible {
                isHostVisible = true
                searchFocused = false
                let shouldPaste = note.userInfo?[AppConstants.Notifications.pasteAfterSelectionUserInfoKey] as? Bool ?? false
                pasteAfterSelection = shouldPaste
                if shouldPaste {
                    showingSettings = false
                    selectedTab = .clipboard
                }
                selectFirst(in: shouldPaste ? .clipboard : selectedTab)
                focusKeyboardNavigation()
            } else {
                isHostVisible = false
                // Leave Settings while hidden so the next shortcut open does
                // not flash it.
                if pasteAfterSelection { showingSettings = false }
                pasteAfterSelection = false
                keyboardNavigationFocused = false
            }
        }
    }

    /// Deferred one run loop: the target view may still be mounting.
    private func focusKeyboardNavigation() {
        DispatchQueue.main.async {
            keyboardNavigationFocused = pasteAfterSelection || selectedTab.group == .history
        }
    }

    // MARK: - Layout

    private var homeView: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            contentColumn
        }
        .background(Theme.contentBackground)
        .onChange(of: selectedTab) { _, _ in
            // Switching tabs unfocuses the search field; per-tab queries are preserved.
            searchFocused = false
            selectFirst(in: selectedTab)
            if selectedTab.group == .history {
                keyboardNavigationFocused = true
            }
        }
        // Restores arrow-key navigation when returning from Settings.
        .onAppear { focusKeyboardNavigation() }
        // A changed key cancels the running search and starts over.
        .task(id: searchKey(for: selectedTab)) { await updateSearchMatches() }
        .focusable()
        .focused($keyboardNavigationFocused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) {
            moveKeyboardSelection(by: -1)
            return keyboardItems.isEmpty ? .ignored : .handled
        }
        .onKeyPress(.downArrow) {
            moveKeyboardSelection(by: 1)
            return keyboardItems.isEmpty ? .ignored : .handled
        }
        .onKeyPress(.return) {
            activateKeyboardSelection() ? .handled : .ignored
        }
        .onKeyPress(.escape) {
            NotificationCenter.default.post(
                name: AppConstants.Notifications.dismissPopover,
                object: nil
            )
            return .handled
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        SidebarRail {
            Image("Phulcopy")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 26, height: 26)
                .padding(.bottom, 4)
                .help(AppConstants.appName)

            SidebarDivider()

            ForEach(MainTab.allCases.filter { $0.group == .history }, id: \.self, content: railButton)

            SidebarDivider()

            ForEach(MainTab.allCases.filter { $0.group == .security }, id: \.self, content: railButton)
        } bottom: {
            SidebarButton(systemImage: "gear", title: "Preferences") {
                showingSettings = true
            }
            .overlay(alignment: .topTrailing) {
                if updateService.updateAvailable {
                    Circle()
                        .fill(accent)
                        .frame(width: 7, height: 7)
                        .padding(5)
                        .allowsHitTesting(false)
                        .accessibilityLabel("Update available")
                }
            }
            SidebarButton(systemImage: "power", title: "Quit Phulcopy") {
                NSApplication.shared.terminate(nil)
            }
        }
        .simultaneousGesture(
            TapGesture().onEnded { searchFocused = false }
        )
    }

    private func railButton(_ tab: MainTab) -> some View {
        SidebarButton(
            systemImage: selectedTab == tab ? tab.selectedIcon : tab.icon,
            title: tab.title,
            isSelected: selectedTab == tab
        ) {
            selectedTab = tab
        }
    }

    // MARK: - Content

    private var contentColumn: some View {
        VStack(spacing: 0) {
            contentHeader

            if selectedTab.isSearchable && !(selectedTab == .authenticator && showingTOTPAddForm) {
                searchBar
            }

            Group {
                switch selectedTab {
                case .clipboard:
                    clipboardTab
                case .favorites:
                    favoritesTab
                case .generate:
                    PasswordGeneratorView(
                        isHostVisible: isHostVisible,
                        onCopied: { handleCopied(message: "Password Copied") }
                    )
                case .authenticator:
                    TOTPView(
                        searchText: totpSearchText,
                        showingAddForm: $showingTOTPAddForm,
                        onCopied: { handleCopied(message: $0) }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Tapping any list/control area below the search bar releases focus
            // from the field (simultaneous — does not block row buttons).
            .simultaneousGesture(
                TapGesture().onEnded { searchFocused = false }
            )
        }
    }

    private var contentHeader: some View {
        PaneHeader(title: selectedTab.title, subtitle: headerSubtitle) {
            headerActions

            Button {
                privateMode.toggle()
            } label: {
                // Expands into a labeled warning pill while ON so the paused
                // capture state is impossible to miss.
                HStack(spacing: 4) {
                    Image(systemName: privateMode ? "eye.slash.fill" : "eye")
                        .appFont(.iconButton)
                    if privateMode {
                        Text("Private")
                            .appFont(.meta).fontWeight(.semibold)
                    }
                }
                .foregroundStyle(privateMode ? Theme.warning : .secondary)
                .padding(.horizontal, privateMode ? 8 : 0)
                .padding(.vertical, privateMode ? 3 : 0)
                .background(Capsule().fill(privateMode ? Theme.warning.opacity(0.15) : .clear))
            }
            .buttonStyle(.borderless)
            .help(privateMode ? "Private Mode is ON — copies are not being captured" : "Private Mode is OFF")
        }
    }

    private var headerSubtitle: String? {
        switch selectedTab {
        case .clipboard:
            return countLabel(clipboardManager.clipboardItems.count, "item")
        case .favorites:
            return countLabel(clipboardManager.favoriteItems.count, "item")
        case .generate:
            return "Secure random passwords"
        case .authenticator:
            return countLabel(totpStore.accounts.count, "account")
        }
    }

    private func countLabel(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    @ViewBuilder
    private var headerActions: some View {
        switch selectedTab {
        case .clipboard:
            Button("Clear") {
                clipboardManager.clearClipboard()
            }
            .controlSize(.small)
            .disabled(clipboardManager.clipboardItems.isEmpty)
            .help("Clear clipboard history (favorites will be preserved)")
        case .authenticator:
            Button {
                showingTOTPAddForm = true
            } label: {
                Label("Add", systemImage: "plus")
            }
            .controlSize(.small)
            .disabled(showingTOTPAddForm)
            .help("Add an account from a setup key or otpauth:// link")
        case .favorites, .generate:
            EmptyView()
        }
    }

    // MARK: - Search

    /// Active query for the currently visible searchable tab.
    private var searchText: String {
        switch selectedTab {
        case .favorites: favoritesSearchText
        case .authenticator: totpSearchText
        default: clipboardSearchText
        }
    }

    /// What the single TextField binds to — writes go to the active tab's store.
    private var activeSearchBinding: Binding<String> {
        Binding(
            get: { searchText },
            set: { newValue in
                switch selectedTab {
                case .favorites: favoritesSearchText = newValue
                case .authenticator: totpSearchText = newValue
                default: clipboardSearchText = newValue
                }
            }
        )
    }

    /// Every stored item of a clipping tab, newest first.
    private func sourceItems(for tab: MainTab) -> [ClipboardItem] {
        switch tab {
        case .clipboard: clipboardManager.clipboardItems
        case .favorites: clipboardManager.favoriteItems
        default: []
        }
    }

    /// nil when the tab lists no clippings or its query is blank.
    private func searchKey(for tab: MainTab) -> SearchKey? {
        guard tab.group == .history else { return nil }
        let query = (tab == .favorites ? favoritesSearchText : clipboardSearchText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        return SearchKey(tab: tab, query: query, itemIds: sourceItems(for: tab).map(\.id))
    }

    private func isSearchPending(in tab: MainTab) -> Bool {
        guard let key = searchKey(for: tab) else { return false }
        return searchMatches[tab]?.key != key
    }

    /// Rows of a tab. Caps apply AFTER filtering so the search sees every stored
    /// item, not just the first `displayClippings` (favorites have no such cap).
    /// The visible-count chunk keeps first render cheap; it grows on scroll.
    private func visibleItems(in tab: MainTab) -> [ClipboardItem] {
        let items = sourceItems(for: tab)
        let limit = tab == .clipboard ? min(displayClippings, visibleCount) : visibleCount
        guard searchKey(for: tab) != nil, let matches = searchMatches[tab] else {
            return Array(items.prefix(limit))
        }
        let itemsById = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return Array(matches.ids.lazy.compactMap { itemsById[$0] }.prefix(limit))
    }

    private var keyboardItems: [ClipboardItem] { visibleItems(in: selectedTab) }

    private func updateSearchMatches() async {
        let tab = selectedTab
        guard let key = searchKey(for: tab) else {
            if searchMatches[tab] != nil { searchMatches[tab] = nil }
            return
        }
        guard searchMatches[tab]?.key != key,
              let ids = await fuzzyMatchIds(sourceItems(for: tab), query: key.query),
              !Task.isCancelled else { return }
        searchMatches[tab] = SearchMatches(key: key, ids: ids)
        if selectFirstWhenSearchLands {
            selectFirst(in: tab)
        }
    }

    private func selectFirst(in tab: MainTab) {
        selectAndReveal(visibleItems(in: tab).first?.id)
        selectFirstWhenSearchLands = isSearchPending(in: tab)
    }

    private func selectAndReveal(_ id: UUID?) {
        selectFirstWhenSearchLands = false
        keyboardSelectionId = id
        scrollRequest += 1
    }

    private func moveKeyboardSelection(by offset: Int) {
        let items = keyboardItems
        guard !items.isEmpty else {
            keyboardSelectionId = nil
            return
        }

        guard let keyboardSelectionId,
              let currentIndex = items.firstIndex(where: { $0.id == keyboardSelectionId }) else {
            selectAndReveal(offset < 0 ? items.last?.id : items.first?.id)
            return
        }

        let nextIndex = (currentIndex + offset + items.count) % items.count
        selectAndReveal(items[nextIndex].id)
    }

    private func activateKeyboardSelection() -> Bool {
        guard let keyboardSelectionId,
              let item = keyboardItems.first(where: { $0.id == keyboardSelectionId }) else { return false }

        clipboardManager.copyToClipboard(item)
        if pasteAfterSelection {
            NotificationCenter.default.post(
                name: AppConstants.Notifications.pasteToPreviousApplication,
                object: nil
            )
        }
        return true
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .appFont(.body)
                .foregroundStyle(Color.secondary)
            TextField(selectedTab.searchPrompt, text: activeSearchBinding)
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
                        .foregroundStyle(Color.secondary)
                        .frame(minWidth: 22, minHeight: 22)
                }
                .buttonStyle(.borderless)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .themedCard(radius: Theme.Radius.large)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.large)
                .strokeBorder(accent.opacity(searchFocused ? 0.7 : 0), lineWidth: 1.5)
        )
        .animation(.easeOut(duration: 0.15), value: searchFocused)
        .onKeyPress(.escape) {
            searchFocused = false
            return .handled
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    /// Shown when the source list is non-empty but the query matched nothing.
    @ViewBuilder
    private func emptySearchState() -> some View {
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .appFont(.largeTitle)
                .foregroundStyle(Color.secondary)
            Text("No matches for \"\(term)\"")
                .appFont(.headline)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
            Text("Try a different search term")
                .appFont(.subheadline)
                .foregroundStyle(Color.primary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    // MARK: - Tabs

    private var clipboardTab: some View {
        itemTab(
            source: clipboardManager.clipboardItems,
            filtered: visibleItems(in: .clipboard),
            isSearchPending: isSearchPending(in: .clipboard),
            cap: displayClippings,
            emptyIcon: "clipboard",
            emptyTitle: "No clipboard items yet",
            emptyHint: "Copy something to get started"
        )
    }

    private var favoritesTab: some View {
        itemTab(
            source: clipboardManager.favoriteItems,
            filtered: visibleItems(in: .favorites),
            isSearchPending: isSearchPending(in: .favorites),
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
        isSearchPending: Bool,
        cap: Int,
        emptyIcon: String,
        emptyTitle: String,
        emptyHint: String
    ) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    if source.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: emptyIcon)
                                .appFont(.largeTitle)
                                .foregroundStyle(Color.secondary)
                            Text(emptyTitle)
                                .appFont(.headline)
                                .foregroundStyle(Color.secondary)
                            Text(emptyHint)
                                .appFont(.subheadline)
                                .foregroundStyle(Color.primary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(40)
                    } else if filtered.isEmpty {
                        if !isSearchPending { emptySearchState() }
                    } else {
                        ForEach(
                            Array(filtered.enumerated()),
                            id: \.element.id
                        ) { index, item in
                            ClipboardItemRow(
                                item: item,
                                index: index,
                                isActive: keyboardSelectionId == item.id,
                                pasteAfterCopy: pasteAfterSelection,
                                onSelect: { keyboardSelectionId = item.id }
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
            .onChange(of: scrollRequest) {
                guard let keyboardSelectionId else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(keyboardSelectionId, anchor: .center)
                }
            }
        }
    }

    // MARK: - Copied Overlay

    private var copiedOverlay: some View {
        ZStack {
            Theme.scrim
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .appFont(.iconOverlay)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, accent)
                Text(copiedMessage)
                    .appFont(.headline)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.xLarge))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.xLarge).strokeBorder(Theme.cardStroke, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private func handleCopied(message: String) {
        copiedMessage = message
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
