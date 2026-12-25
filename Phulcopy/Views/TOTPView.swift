/*
 TOTPView.swift
 Phulcopy

 Authenticator tab: live one-time codes and backup codes, split into Localhost / Others.
*/

import AppKit
import SwiftUI

/// Saved in UserDefaults, so don't rename the cases.
nonisolated enum TOTPSegment: String, CaseIterable {
  case localhost
  case others

  var title: String {
    switch self {
    case .localhost: "Localhost"
    case .others: "Others"
    }
  }

  func contains(_ account: TOTPAccount) -> Bool {
    account.isLocalhost == (self == .localhost)
  }
}

struct TOTPView: View {
  let searchText: String
  @Binding var showingAddForm: Bool
  /// The countdowns stop while this is `false`.
  let isHostVisible: Bool
  /// Receives the text for the confirmation overlay.
  var onCopied: (String) -> Void

  @Environment(TOTPStore.self) private var store
  @AppStorage(AppConstants.UserDefaultsKeys.totpSegment) private var segment: TOTPSegment = .others

  private var segmentAccounts: [TOTPAccount] {
    store.accounts.filter { segment.contains($0) }
  }

  private var filteredAccounts: [TOTPAccount] {
    fuzzyFilter(segmentAccounts, query: searchText, text: \.searchText)
  }

  var body: some View {
    Group {
      if showingAddForm {
        TOTPAddView(isPresented: $showingAddForm, segment: $segment, isHostVisible: isHostVisible)
      } else {
        VStack(spacing: 0) {
          segmentPicker
          accountList
        }
      }
    }
    .onAppear { store.loadIfNeeded() }
  }

  private var segmentPicker: some View {
    Picker("", selection: $segment) {
      ForEach(TOTPSegment.allCases, id: \.self) { item in
        let count = store.accounts.filter { item.contains($0) }.count
        Text(count > 0 ? "\(item.title) (\(count))" : item.title).tag(item)
      }
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .padding(.horizontal, 16)
    .padding(.bottom, 6)
  }

  // MARK: - List

  private var accountList: some View {
    ScrollView {
      VStack(spacing: 4) {
        if let error = store.lastError {
          errorBanner(error)
        }

        if store.isLoadFailed {
          EmptyView()
        } else if segmentAccounts.isEmpty {
          emptyState
        } else if filteredAccounts.isEmpty {
          noMatchesState
        } else {
          ForEach(filteredAccounts) { account in
            TOTPAccountRow(account: account, isHostVisible: isHostVisible, onCopied: onCopied)
          }
        }
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 4)
    }
  }

  private var emptyState: some View {
    VStack(spacing: 12) {
      Image(systemName: segment == .localhost ? "desktopcomputer" : "lock.shield")
        .appFont(.largeTitle)
        .foregroundStyle(Color.secondary)
      Text(segment == .localhost ? "No localhost accounts" : "No accounts yet")
        .appFont(.headline)
        .foregroundStyle(Color.secondary)
      Text(
        segment == .localhost
          ? "Accounts for local or dev services (localhost, 127.0.0.1, *.local) show here"
          : "Add a setup key or otpauth:// link to generate one-time codes"
      )
      .appFont(.subheadline)
      .foregroundStyle(Color.primary)
      .multilineTextAlignment(.center)
      Button("Add Account") { showingAddForm = true }
        .buttonStyle(.borderedProminent)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(40)
  }

  private var noMatchesState: some View {
    VStack(spacing: 12) {
      Image(systemName: "magnifyingglass")
        .appFont(.largeTitle)
        .foregroundStyle(Color.secondary)
      Text("No matches for \"\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))\"")
        .appFont(.headline)
        .foregroundStyle(Color.secondary)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(40)
  }

  private func errorBanner(_ message: String) -> some View {
    HStack(spacing: 8) {
      Label(message, systemImage: "exclamationmark.triangle.fill")
        .appFont(.caption)
        .foregroundStyle(Theme.warning)
        .frame(maxWidth: .infinity, alignment: .leading)
      if store.isLoadFailed {
        Button("Retry") { store.loadIfNeeded() }
          .controlSize(.small)
      }
    }
    .padding(8)
    .background(RoundedRectangle(cornerRadius: Theme.Radius.medium).fill(Theme.warning.opacity(0.12)))
  }
}

// MARK: - Row

/// Rebuilds its content every second, but only while `isActive`.
private struct SecondTicker<Content: View>: View {
  let isActive: Bool
  @ViewBuilder let content: (Date) -> Content

  var body: some View {
    if isActive {
      TimelineView(.periodic(from: .now, by: 1)) { content($0.date) }
    } else {
      content(.now)
    }
  }
}

private struct TOTPAccountRow: View {
  let account: TOTPAccount
  let isHostVisible: Bool
  var onCopied: (String) -> Void

  @Environment(TOTPStore.self) private var store
  @Environment(ClipboardManager.self) private var clipboardManager
  @State private var isHovered = false
  @State private var confirmingRemoval = false
  @State private var showingBackupCodes = false
  @Environment(\.themeAccent) private var accent

  var body: some View {
    VStack(spacing: 0) {
      // Wraps only the code line, so the 1 s tick doesn't re-evaluate the editor below.
      SecondTicker(isActive: isHostVisible) { now in
        header(now: now)
      }

      if showingBackupCodes {
        BackupCodesPanel(account: account, onCopied: onCopied)
          .padding(.horizontal, 12)
          .padding(.bottom, 10)
      }
    }
    .background(
      RoundedRectangle(cornerRadius: Theme.Radius.medium)
        .fill(Theme.rowFill(accent: accent, isActive: false, isHovered: isHovered || showingBackupCodes))
    )
    .onHover { isHovered = $0 }
    .contextMenu { contextMenu }
  }

  private func header(now: Date) -> some View {
    let code = TOTPGenerator.code(for: account, at: now)
    let remaining = TOTPGenerator.secondsRemaining(for: account, at: now)
    let isExpiring = remaining <= AppConstants.TOTP.expiryWarningSeconds

    return HStack(spacing: 10) {
      Button {
        copyCode(at: now)
      } label: {
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 2) {
            Text(account.title)
              .appFont(.body).fontWeight(.semibold)
              .lineLimit(1)
            if !account.subtitle.isEmpty {
              Text(account.subtitle)
                .appFont(.caption)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
            }
            Text(code.map(TOTPGenerator.formatted) ?? "Invalid key")
              .appFont(.readout, design: .monospaced).fontWeight(.medium)
              .foregroundStyle(code == nil ? Theme.danger : (isExpiring ? Theme.warning : .primary))
              .contentTransition(.numericText())
          }
          .frame(maxWidth: .infinity, alignment: .leading)

          if !confirmingRemoval {
            countdown(remaining: remaining, isExpiring: isExpiring)
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help("Click to copy code")

      if confirmingRemoval {
        removalConfirmation
      } else {
        backupCodesToggle
        Button {
          confirmingRemoval = true
        } label: {
          Image(systemName: "trash")
            .appFont(.iconButton)
            .foregroundStyle(Theme.danger)
        }
        .buttonStyle(.borderless)
        .opacity(isHovered ? 1.0 : 0.3)
        .help("Remove account")
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
  }

  private func countdown(remaining: Int, isExpiring: Bool) -> some View {
    ZStack {
      Circle()
        .stroke(accent.opacity(0.15), lineWidth: 3)
      // Not animated on purpose: a new animation every second never ends, so the
      // rings redrew on every frame and 10 accounts used over 40% CPU. Tiny rings, big
      // appetite.
      Circle()
        .trim(from: 0, to: Double(remaining) / Double(account.period))
        .stroke(isExpiring ? Theme.warning : accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
        .rotationEffect(.degrees(-90))
      Text("\(remaining)")
        .appFont(.meta)
        .monospacedDigit()
        .foregroundStyle(isExpiring ? Theme.warning : .secondary)
    }
    .frame(width: 28, height: 28)
  }

  private var backupCodesToggle: some View {
    Button {
      withAnimation(.easeInOut(duration: 0.2)) { showingBackupCodes.toggle() }
    } label: {
      HStack(spacing: 2) {
        Image(systemName: showingBackupCodes ? "key.fill" : "key")
          .appFont(.body)
        if !account.backupCodes.isEmpty {
          Text("\(account.unusedBackupCodeCount)")
            .appFont(.meta)
            .monospacedDigit()
        }
      }
      .foregroundStyle(account.backupCodes.isEmpty ? .secondary : accent)
    }
    .buttonStyle(.borderless)
    .opacity(account.backupCodes.isEmpty && !isHovered && !showingBackupCodes ? 0.3 : 1.0)
    .help(
      account.backupCodes.isEmpty
        ? "Add backup codes"
        : "\(account.unusedBackupCodeCount) of \(account.backupCodes.count) backup codes left")
  }

  // Inline, because an alert on a transient `NSPopover` can close it or open behind it.
  private var removalConfirmation: some View {
    HStack(spacing: 6) {
      Button("Cancel") { confirmingRemoval = false }
        .controlSize(.small)
      Button("Remove", role: .destructive) { store.remove(account) }
        .controlSize(.small)
        .buttonStyle(.borderedProminent)
        .tint(Theme.danger)
    }
  }

  @ViewBuilder
  private var contextMenu: some View {
    Button(account.isLocalhost ? "Move to Others" : "Move to Localhost") {
      var moved = account
      moved.isLocalhost.toggle()
      store.update(moved)
    }
    Button(showingBackupCodes ? "Hide Backup Codes" : "Show Backup Codes") {
      showingBackupCodes.toggle()
    }
    Divider()
    Button("Remove…", role: .destructive) { confirmingRemoval = true }
  }

  private func copyCode(at date: Date) {
    guard !confirmingRemoval, let code = TOTPGenerator.code(for: account, at: date) else { return }
    clipboardManager.copyOneTimeCode(code)
    onCopied("Code Copied")
  }
}

// MARK: - Backup Codes Panel

private struct BackupCodesPanel: View {
  let account: TOTPAccount
  var onCopied: (String) -> Void

  @Environment(TOTPStore.self) private var store
  @Environment(ClipboardManager.self) private var clipboardManager
  @State private var isEditing = false
  @State private var draft = ""
  @State private var saveFailed = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("Backup codes")
          .appFont(.caption)
          .fontWeight(.semibold)
        if !account.backupCodes.isEmpty && !isEditing {
          Text("\(account.unusedBackupCodeCount) of \(account.backupCodes.count) left")
            .appFont(.caption)
            .foregroundStyle(Color.secondary)
        }
        Spacer()
        if !isEditing {
          Button(account.backupCodes.isEmpty ? "Add" : "Edit") {
            draft = account.backupCodesText
            saveFailed = false
            isEditing = true
          }
          .controlSize(.small)
        }
      }

      if isEditing {
        BackupCodesEditor(text: $draft)
        if saveFailed {
          Text("Not saved. \(store.lastError ?? "Try again.")")
            .appFont(.caption)
            .foregroundStyle(Theme.danger)
        }
        HStack {
          Spacer()
          Button("Cancel") { isEditing = false }
            .controlSize(.small)
          Button("Save") {
            var edited = account
            edited.setBackupCodes(from: draft)
            // Stay open when the Keychain refuses the write, or the typed codes are lost.
            saveFailed = !store.update(edited)
            isEditing = saveFailed
          }
          .controlSize(.small)
          .buttonStyle(.borderedProminent)
        }
      } else if account.backupCodes.isEmpty {
        Text("No backup codes saved. Paste the recovery codes the site gave you.")
          .appFont(.caption)
          .foregroundStyle(Color.secondary)
      } else {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
          ForEach(account.backupCodes) { code in
            codeChip(code)
          }
        }
        Text("Click a code to copy it and mark it used. Right-click to undo.")
          .appFont(.meta)
          .foregroundStyle(Color.secondary)
      }
    }
  }

  private func codeChip(_ code: BackupCode) -> some View {
    Button {
      clipboardManager.copyOneTimeCode(code.code)
      if !code.isUsed { store.setBackupCode(code.id, used: true, in: account) }
      onCopied("Backup Code Copied")
    } label: {
      Text(code.code)
        .appFont(.meta, design: .monospaced)
        .strikethrough(code.isUsed)
        .foregroundStyle(code.isUsed ? Color.secondary : Color.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .themedCard(radius: Theme.Radius.small)
        .opacity(code.isUsed ? 0.6 : 1.0)
    }
    .buttonStyle(.plain)
    .help(code.isUsed ? "Used. Click to copy anyway" : "Copy and mark as used")
    .contextMenu {
      Button(code.isUsed ? "Mark as Unused" : "Mark as Used") {
        store.setBackupCode(code.id, used: !code.isUsed, in: account)
      }
    }
  }
}

private struct BackupCodesEditor: View {
  @Binding var text: String

  var body: some View {
    ZStack(alignment: .topLeading) {
      TextEditor(text: $text)
        .appFont(.meta, design: .monospaced)
        .scrollContentBackground(.hidden)
        .autocorrectionDisabled()
        .padding(4)
      if text.isEmpty {
        Text("One code per line")
          .appFont(.meta, design: .monospaced)
          .foregroundStyle(Color.secondary)
          .padding(.horizontal, 9)
          .padding(.vertical, 4)
          .allowsHitTesting(false)
      }
    }
    .frame(height: 90)
    .background(RoundedRectangle(cornerRadius: Theme.Radius.medium).fill(Theme.inputBackground))
    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.medium).strokeBorder(Theme.cardStroke, lineWidth: 0.5))
  }
}

// MARK: - Add Form

/// Form state for `TOTPAddView`, including URI autofill and parsing.
struct TOTPAddDraft {
  var input = ""
  var issuer = ""
  var accountName = ""
  var isLocalhost = false
  /// Stops auto-detection from overriding the user's choice.
  var localhostTouched = false
  var backupCodesText = ""
  var algorithm: TOTPAccount.Algorithm = .sha1
  var digits = AppConstants.TOTP.defaultDigits
  var period = AppConstants.TOTP.defaultPeriod
  var showAdvanced = false
  /// What the last valid link filled in, so replacing the link can undo it.
  private var filledFromLink: TOTPAccount?

  var parsed: Result<TOTPAccount, any Error> {
    Result {
      var account = try TOTPAccount.parse(input, issuer: issuer, accountName: accountName)
      account.algorithm = algorithm
      account.digits = digits
      account.period = period
      account.isLocalhost = isLocalhost
      account.setBackupCodes(from: backupCodesText)
      return account
    }
  }

  mutating func updateInput(_ text: String) {
    input = text
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard TOTPAccount.looksLikeURI(trimmed) else {
      clearLinkValues()
      return
    }
    guard let account = try? TOTPAccount.parse(trimmed) else { return }
    filledFromLink = account
    issuer = account.issuer
    accountName = account.accountName
    algorithm = account.algorithm
    digits = account.digits
    period = account.period
    if account.algorithm != .sha1 || account.digits != AppConstants.TOTP.defaultDigits
      || account.period != AppConstants.TOTP.defaultPeriod
    {
      showAdvanced = true
    }
  }

  /// A plain key carries no settings, so one typed over a link must not keep the link's:
  /// its codes would be wrong. Values the user changed since then stay.
  private mutating func clearLinkValues() {
    guard let link = filledFromLink else { return }
    filledFromLink = nil
    if issuer == link.issuer { issuer = "" }
    if accountName == link.accountName { accountName = "" }
    if algorithm == link.algorithm { algorithm = .sha1 }
    if digits == link.digits { digits = AppConstants.TOTP.defaultDigits }
    if period == link.period { period = AppConstants.TOTP.defaultPeriod }
  }
}

private struct TOTPAddView: View {
  @Binding var isPresented: Bool
  /// Switches to the new account's segment on save.
  @Binding var segment: TOTPSegment
  let isHostVisible: Bool

  @Environment(TOTPStore.self) private var store

  @State private var draft = TOTPAddDraft()
  @State private var saveError: String?

  private var periodChoices: [Int] {
    Array(Set(AppConstants.TOTP.periodOptions + [draft.period])).sorted()
  }

  private var backupCodeCount: Int {
    TOTPAccount.parseBackupCodes(draft.backupCodesText).count
  }

  private var inputBinding: Binding<String> {
    Binding(
      get: { draft.input },
      set: {
        saveError = nil
        draft.updateInput($0)
      }
    )
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text("Add Account")
          .appFont(.headline)

        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text("Setup key or otpauth:// link")
              .appFont(.subheadline)
            Spacer()
            Button {
              if let text = NSPasteboard.general.string(forType: .string) {
                saveError = nil
                draft.updateInput(text.trimmingCharacters(in: .whitespacesAndNewlines))
              }
            } label: {
              Label("Paste", systemImage: "doc.on.clipboard")
            }
            .controlSize(.small)
          }
          TextField("JBSW Y3DP EHPK 3PXP", text: inputBinding, axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .appFont(.body, design: .monospaced)
            .lineLimit(1...4)
            .autocorrectionDisabled()
        }

        labeledField("Issuer", placeholder: "e.g. GitHub or localhost:3000", text: $draft.issuer)
        labeledField("Account", placeholder: "e.g. you@example.com", text: $draft.accountName)

        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("Localhost account")
            Text("List under Localhost instead of Others")
              .appFont(.caption)
              .foregroundStyle(Color.secondary)
          }
          Spacer()
          Toggle(
            "",
            isOn: Binding(
              get: { draft.isLocalhost },
              set: {
                draft.isLocalhost = $0
                draft.localhostTouched = true
              }
            )
          )
          .labelsHidden()
          .toggleStyle(.switch)
        }

        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text("Backup codes")
              .appFont(.subheadline)
            Text("optional")
              .appFont(.caption)
              .foregroundStyle(Color.secondary)
            Spacer()
            if backupCodeCount > 0 {
              Text("\(backupCodeCount) codes")
                .appFont(.caption)
                .foregroundStyle(Color.secondary)
            }
          }
          BackupCodesEditor(text: $draft.backupCodesText)
        }

        DisclosureGroup("Advanced", isExpanded: $draft.showAdvanced) {
          VStack(spacing: 8) {
            Picker("Algorithm", selection: $draft.algorithm) {
              ForEach(TOTPAccount.Algorithm.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Digits", selection: $draft.digits) {
              ForEach(Array(AppConstants.TOTP.allowedDigits), id: \.self) { Text("\($0)").tag($0) }
            }
            Picker("Period", selection: $draft.period) {
              ForEach(periodChoices, id: \.self) { Text("\($0) seconds").tag($0) }
            }
          }
          .padding(.top, 6)
        }

        preview

        HStack {
          Button("Cancel") { isPresented = false }
            .keyboardShortcut(.cancelAction)
          Spacer()
          Button("Add Account", action: save)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled((try? draft.parsed.get()) == nil)
        }
      }
      .padding(16)
    }
    .onAppear { draft.isLocalhost = segment == .localhost }
    .onChange(of: draft.issuer) { _, _ in detectLocalhost() }
    .onChange(of: draft.accountName) { _, _ in detectLocalhost() }
  }

  private func labeledField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).appFont(.subheadline)
      TextField(placeholder, text: text)
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
    }
  }

  /// Shows a live code, so the user can check the key before saving, or the error.
  @ViewBuilder
  private var preview: some View {
    if let saveError {
      Label(saveError, systemImage: "exclamationmark.triangle.fill")
        .appFont(.caption)
        .foregroundStyle(Theme.danger)
    } else if !draft.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      switch draft.parsed {
      case .success(let account):
        SecondTicker(isActive: isHostVisible) { now in
          HStack {
            Text("Current code")
              .appFont(.caption)
              .foregroundStyle(Color.secondary)
            Text(TOTPGenerator.code(for: account, at: now).map(TOTPGenerator.formatted) ?? "—")
              .appFont(.body, design: .monospaced)
            Spacer()
            Text("\(TOTPGenerator.secondsRemaining(for: account, at: now))s")
              .appFont(.caption)
              .monospacedDigit()
              .foregroundStyle(Color.secondary)
          }
        }
      case .failure(let error):
        Label(error.localizedDescription, systemImage: "exclamationmark.circle")
          .appFont(.caption)
          .foregroundStyle(Theme.warning)
      }
    }
  }

  /// Keeps the toggle in sync with the labels until the user sets it by hand.
  private func detectLocalhost() {
    guard !draft.localhostTouched else { return }
    draft.isLocalhost =
      segment == .localhost
      || TOTPAccount.looksLikeLocalhost(draft.issuer)
      || TOTPAccount.looksLikeLocalhost(draft.accountName)
  }

  private func save() {
    do {
      let account = try draft.parsed.get()
      try store.add(account)
      segment = account.isLocalhost ? .localhost : .others
      isPresented = false
    } catch {
      saveError = error.localizedDescription
    }
  }
}
