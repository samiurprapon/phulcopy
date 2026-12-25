/*
 MainView.swift
 Phulcopy

 Created by Samiur Prapon on 31/5/25.
*/

import AppKit
import Foundation
import SwiftUI

/// Case order is the rail order.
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

/// Tracks keyboard selection and how many rows are loaded so wrapping or paging
/// never stops early at the first lazy chunk.
nonisolated struct ListSelectionState {
  var selectedId: UUID?
  var visibleCount: Int = AppConstants.Clipboard.loadChunkSize

  func itemForActivation(in items: [ClipboardItem], searchPending: Bool) -> ClipboardItem? {
    guard !searchPending, let selectedId else { return nil }
    return items.first { $0.id == selectedId }
  }

  @discardableResult
  mutating func reconcile(with ids: [UUID], preferFirst: Bool) -> UUID? {
    guard let first = ids.first else {
      selectedId = nil
      return nil
    }
    if !preferFirst, let selectedId, ids.contains(selectedId) { return selectedId }
    selectedId = first
    return first
  }

  @discardableResult
  mutating func move(by offset: Int, in ids: [UUID]) -> UUID? {
    guard !ids.isEmpty else {
      selectedId = nil
      return nil
    }
    let nextIndex: Int
    if let selectedId, let currentIndex = ids.firstIndex(of: selectedId) {
      nextIndex = (currentIndex + offset + ids.count) % ids.count
    } else {
      nextIndex = offset < 0 ? ids.count - 1 : 0
    }
    if nextIndex >= visibleCount {
      visibleCount = nextIndex + 1
    }
    selectedId = ids[nextIndex]
    return selectedId
  }
}

struct MainView: View {
  @Environment(ClipboardManager.self) private var clipboardManager
  @Environment(TOTPStore.self) private var totpStore
  @Environment(UpdateService.self) private var updateService
  @Environment(\.themeAccent) private var accent
  @Environment(\.hostWindow) private var hostWindow
  @AppStorage(AppConstants.UserDefaultsKeys.selectedMainTab) private var selectedTab: MainTab = .clipboard
  @State private var showingSettings = false
  @AppStorage(AppConstants.UserDefaultsKeys.displayClippings) private var displayClippings: Int = AppConstants
    .Clipboard.defaultDisplayLimit
  @AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
  @AppStorage(AppConstants.UserDefaultsKeys.copyNoticeDuration) private var copyNoticeDuration: Double = AppConstants
    .Password.defaultNoticeDuration
  @AppStorage(AppConstants.UserDefaultsKeys.closeAfterCopy) private var closeAfterCopy: Bool = false
  @State private var showCopiedMessage: Bool = false
  @State private var copiedMessage = "Password Copied"
  @State private var copiedTimer = SingleShotTimer()
  @State private var historyQuery: String = ""
  @State private var favoritesQuery: String = ""
  @State private var totpQuery: String = ""
  // Latest finished search per tab, shown until the next one finishes.
  @State private var searchMatches: [MainTab: SearchMatches] = [:]
  // The list was reset to its top while a search was still running.
  @State private var selectFirstOnResult = false
  @State private var addingAccount = false
  @State private var selection = ListSelectionState()
  // Bumped to scroll the selection into view. Not tied to `selection.selectedId`,
  // because clicking a row must not move the list.
  @State private var scrollRequest = 0
  // Hosts are created at first show, so a new view starts out visible.
  @State private var isHostVisible = true
  @State private var pasteOnSelect = false
  /// Bumped on open and every minute while visible so `.equatable()` rows refresh `timeAgo`.
  @State private var referenceDate = Date()
  @FocusState private var searchFocused: Bool
  @FocusState private var listFocused: Bool
  // Clamp when reading: the saved values can be out of range.
  @AppStorage(AppConstants.UserDefaultsKeys.popoverWidth) private var popoverWidth: Int = AppConstants.UI
    .defaultPopoverWidth
  @AppStorage(AppConstants.UserDefaultsKeys.popoverHeight) private var popoverHeight: Int = AppConstants.UI
    .defaultPopoverHeight

  private var clampedFrame: CGSize {
    CGSize(
      width: min(max(popoverWidth, AppConstants.UI.minPopoverWidth), AppConstants.UI.maxPopoverWidth),
      height: min(max(popoverHeight, AppConstants.UI.minPopoverHeight), AppConstants.UI.maxPopoverHeight)
    )
  }

  var body: some View {
    ZStack {
      // Both screens have the same rail, so cross-fade; a slide would move the rail too.
      if showingSettings {
        SettingsView(showingSettings: $showingSettings)
          .transition(.opacity)
      } else {
        homeView
          .transition(.opacity)
      }

      if showCopiedMessage {
        copiedOverlay
          .transition(.opacity)
      }
    }
    .animation(.easeInOut(duration: 0.2), value: showingSettings)
    .frame(width: clampedFrame.width, height: clampedFrame.height)
    // On the root, not `homeView`, to keep tracking paste mode while Settings is open.
    .onReceive(NotificationCenter.default.publisher(for: AppConstants.Notifications.popoverVisibilityChanged)) {
      note in
      guard note.userInfo?[AppConstants.Notifications.hostKey] as? HostWindow == hostWindow else { return }
      // The view outlives each close, so reset the focus: the search field
      // should take it only on click.
      if let visible = note.userInfo?[AppConstants.Notifications.visibilityKey] as? Bool, visible {
        isHostVisible = true
        referenceDate = Date()
        searchFocused = false
        let shouldPaste = note.userInfo?[AppConstants.Notifications.pasteOnSelectKey] as? Bool ?? false
        pasteOnSelect = shouldPaste
        if shouldPaste {
          showingSettings = false
          selectedTab = .clipboard
        }
        selectFirst(in: shouldPaste ? .clipboard : selectedTab)
        focusKeyboardNavigation()
      } else {
        isHostVisible = false
        copiedTimer.cancel()
        showCopiedMessage = false
        // Leave Settings while hidden, or it flashes on the next open.
        if pasteOnSelect { showingSettings = false }
        pasteOnSelect = false
        listFocused = false
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: AppConstants.Notifications.hostWillShow)) { note in
      guard note.userInfo?[AppConstants.Notifications.hostKey] as? HostWindow == hostWindow else { return }
      isHostVisible = true
      referenceDate = Date()
    }
    .task(id: isHostVisible) {
      guard isHostVisible else { return }
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(60))
        guard !Task.isCancelled else { break }
        referenceDate = Date()
      }
    }
  }

  /// Deferred one run loop: the target view may still be mounting.
  private func focusKeyboardNavigation() {
    DispatchQueue.main.async {
      listFocused = pasteOnSelect || selectedTab.group == .history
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
      searchFocused = false
      selectFirst(in: selectedTab)
      if selectedTab.group == .history {
        listFocused = true
      }
    }
    // Restores arrow-key navigation when returning from Settings.
    .onAppear { focusKeyboardNavigation() }
    .task(id: searchKey(for: selectedTab)) { await updateSearchMatches() }
    .focusable()
    .focused($listFocused)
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

      if selectedTab.isSearchable && !(selectedTab == .authenticator && addingAccount) {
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
            searchText: totpQuery,
            showingAddForm: $addingAccount,
            isHostVisible: isHostVisible,
            onCopied: { handleCopied(message: $0) }
          )
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      // Simultaneous, so a tap unfocuses the search field without blocking row buttons.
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
        // Shows a label while on, so nobody misses that capture is paused.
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
      return countLabel(sourceItems(for: .clipboard).count, "item")
    case .favorites:
      return countLabel(sourceItems(for: .favorites).count, "item")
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
      .disabled(sourceItems(for: .clipboard).isEmpty)
      .help("Clear clipboard history (favorites will be preserved)")
    case .authenticator:
      Button {
        addingAccount = true
      } label: {
        Label("Add", systemImage: "plus")
      }
      .controlSize(.small)
      .disabled(addingAccount || totpStore.isLoadFailed)
      .help("Add an account from a setup key or otpauth:// link")
    case .favorites, .generate:
      EmptyView()
    }
  }

  // MARK: - Search

  private var searchText: String {
    switch selectedTab {
    case .favorites: favoritesQuery
    case .authenticator: totpQuery
    default: historyQuery
    }
  }

  private var searchBinding: Binding<String> {
    Binding(
      get: { searchText },
      set: { newValue in
        switch selectedTab {
        case .favorites: favoritesQuery = newValue
        case .authenticator: totpQuery = newValue
        default: historyQuery = newValue
        }
      }
    )
  }

  /// Empty while the window is hidden. `body` must read the lists only through here:
  /// reading them directly makes SwiftUI rebuild the hidden rows on every copy.
  private func sourceItems(for tab: MainTab) -> [ClipboardItem] {
    guard isHostVisible else { return [] }
    return switch tab {
    case .clipboard: clipboardManager.clipboardItems
    case .favorites: clipboardManager.favoriteItems
    default: []
    }
  }

  /// `nil` when the tab lists no clippings or its query is blank.
  private func searchKey(for tab: MainTab) -> SearchKey? {
    guard tab.group == .history else { return nil }
    let query = (tab == .favorites ? favoritesQuery : historyQuery)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return nil }
    return SearchKey(tab: tab, query: query, itemIds: sourceItems(for: tab).map(\.id))
  }

  private func isSearchPending(in tab: MainTab) -> Bool {
    guard let key = searchKey(for: tab) else { return false }
    return searchMatches[tab]?.key != key
  }

  /// All matching items up to the tab's display cap (ignoring lazy chunking).
  private func cappedItems(in tab: MainTab) -> [ClipboardItem] {
    let items = sourceItems(for: tab)
    let cap = tab == .clipboard ? displayClippings : items.count
    guard searchKey(for: tab) != nil, let matches = searchMatches[tab] else {
      return Array(items.prefix(cap))
    }
    let itemsById = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return Array(matches.ids.lazy.compactMap { itemsById[$0] }.prefix(cap))
  }

  /// Limits apply after filtering, so the search covers every stored item. Favorites
  /// have no `displayClippings` limit.
  private func visibleItems(in tab: MainTab) -> [ClipboardItem] {
    Array(cappedItems(in: tab).prefix(selection.visibleCount))
  }

  private var keyboardItems: [ClipboardItem] { cappedItems(in: selectedTab) }

  private func updateSearchMatches() async {
    // The lists read as empty while hidden. Keep the last results for the next open.
    guard isHostVisible else { return }
    let tab = selectedTab
    guard let key = searchKey(for: tab) else {
      if searchMatches[tab] != nil {
        searchMatches[tab] = nil
        reconcileSelection(in: tab, preferFirst: true)
      }
      return
    }
    let queryChanged = searchMatches[tab]?.key.query != key.query
    guard searchMatches[tab]?.key != key else { return }
    if queryChanged {
      do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
    }
    guard !Task.isCancelled,
      let ids = await fuzzyMatchIds(sourceItems(for: tab), query: key.query),
      !Task.isCancelled
    else { return }
    searchMatches[tab] = SearchMatches(key: key, ids: ids)
    reconcileSelection(in: tab, preferFirst: selectFirstOnResult || queryChanged)
  }

  private func reconcileSelection(in tab: MainTab, preferFirst: Bool) {
    let ids = cappedItems(in: tab).map(\.id)
    let previous = selection.selectedId
    let next = selection.reconcile(with: ids, preferFirst: preferFirst)
    selectFirstOnResult = false
    if next != previous {
      scrollRequest += 1
    }
  }

  private func selectFirst(in tab: MainTab) {
    selectAndReveal(cappedItems(in: tab).first?.id)
    selectFirstOnResult = isSearchPending(in: tab)
  }

  private func selectAndReveal(_ id: UUID?) {
    selectFirstOnResult = false
    selection.selectedId = id
    scrollRequest += 1
  }

  private func moveKeyboardSelection(by offset: Int) {
    let ids = keyboardItems.map(\.id)
    let next = selection.move(by: offset, in: ids)
    selectFirstOnResult = false
    if next != nil {
      scrollRequest += 1
    }
  }

  private func activateKeyboardSelection() -> Bool {
    guard
      let item = selection.itemForActivation(
        in: keyboardItems, searchPending: isSearchPending(in: selectedTab)
      )
    else { return false }

    guard clipboardManager.copyToClipboard(item) else { return false }
    if pasteOnSelect {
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
      TextField(selectedTab.searchPrompt, text: searchBinding)
        .textFieldStyle(.plain)
        .appFont(.body)
        .autocorrectionDisabled()
        .focused($searchFocused)
        .focusEffectDisabled()
        .onSubmit {
          if selectedTab.group == .history {
            _ = activateKeyboardSelection()
          }
        }
      if !searchText.isEmpty {
        Button {
          searchBinding.wrappedValue = ""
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
      if selectedTab.group == .history {
        listFocused = true
      }
      return .handled
    }
    .padding(.horizontal, 16)
    .padding(.bottom, 8)
  }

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
      source: sourceItems(for: .clipboard),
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
      source: sourceItems(for: .favorites),
      filtered: visibleItems(in: .favorites),
      isSearchPending: isSearchPending(in: .favorites),
      cap: .max,
      emptyIcon: "star",
      emptyTitle: "No favorites yet",
      emptyHint: "Star items from clipboard to add them here"
    )
  }

  /// Clipping list for one tab. Shows `visibleCount` rows and adds more on scroll, up
  /// to `cap`.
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
          if !isHostVisible {
            EmptyView()
          } else if source.isEmpty {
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
                isActive: selection.selectedId == item.id,
                pasteAfterCopy: pasteOnSelect,
                referenceDate: referenceDate,
                onSelect: { selection.selectedId = item.id }
              )
              .equatable()
            }

            // The lazy stack builds this only when it scrolls into view.
            if filtered.count == selection.visibleCount && selection.visibleCount < cap {
              Color.clear
                .frame(height: 1)
                .onAppear { selection.visibleCount += AppConstants.Clipboard.loadChunkSize }
            }
          }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
      }
      .onChange(of: scrollRequest) {
        guard let selectedId = selection.selectedId else { return }
        withAnimation(.easeOut(duration: 0.12)) {
          proxy.scrollTo(selectedId, anchor: .center)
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
    let duration = copyNoticeDuration
    let shouldDismiss = closeAfterCopy
    withAnimation { showCopiedMessage = true }
    copiedTimer.schedule(after: .seconds(duration)) {
      withAnimation { showCopiedMessage = false }
      if shouldDismiss && isHostVisible {
        NotificationCenter.default.post(name: AppConstants.Notifications.dismissPopover, object: nil)
      }
    }
  }
}
