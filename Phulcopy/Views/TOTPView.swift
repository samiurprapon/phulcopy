/*
 TOTPView.swift
 Phulcopy

 Authenticator tab: live one-time codes and backup codes, split into Localhost / Others.
*/

import AppKit
import SwiftUI

/// Which accounts the Authenticator tab lists; persisted so the tab reopens where it was.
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
	/// Called after something is copied, with the confirmation overlay text.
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
				TOTPAddView(isPresented: $showingAddForm, segment: $segment)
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

				if segmentAccounts.isEmpty {
					emptyState
				} else if filteredAccounts.isEmpty {
					noMatchesState
				} else {
					ForEach(filteredAccounts) { account in
						TOTPAccountRow(account: account, onCopied: onCopied)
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
			Text(segment == .localhost
				? "Accounts for local or dev services (localhost, 127.0.0.1, *.local) show here"
				: "Add a setup key or otpauth:// link to generate one-time codes")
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
		Label(message, systemImage: "exclamationmark.triangle.fill")
			.appFont(.caption)
			.foregroundStyle(Theme.warning)
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(8)
			.background(RoundedRectangle(cornerRadius: Theme.Radius.medium).fill(Theme.warning.opacity(0.12)))
	}
}

// MARK: - Row

private struct TOTPAccountRow: View {
	let account: TOTPAccount
	var onCopied: (String) -> Void

	@Environment(TOTPStore.self) private var store
	@Environment(ClipboardManager.self) private var clipboardManager
	@State private var isHovered = false
	@State private var confirmingRemoval = false
	@State private var showingBackupCodes = false
	@Environment(\.themeAccent) private var accent

	var body: some View {
		VStack(spacing: 0) {
			// The 1 s tick wraps only the code line, so the backup-code editor
			// below is not re-evaluated every second while typing.
			TimelineView(.periodic(from: .now, by: 1)) { context in
				Button { copyCode(at: context.date) } label: {
					header(now: context.date)
				}
				.buttonStyle(.plain)
				.help("Click to copy code")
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

			if confirmingRemoval {
				removalConfirmation
			} else {
				countdown(remaining: remaining, isExpiring: isExpiring)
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
		.contentShape(Rectangle())
	}

	private func countdown(remaining: Int, isExpiring: Bool) -> some View {
		ZStack {
			Circle()
				.stroke(accent.opacity(0.15), lineWidth: 3)
			Circle()
				.trim(from: 0, to: Double(remaining) / Double(account.period))
				.stroke(isExpiring ? Theme.warning : accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
				.rotationEffect(.degrees(-90))
				.animation(.linear(duration: 1), value: remaining)
			Text("\(remaining)")
				.appFont(.meta)
				.monospacedDigit()
				.foregroundStyle(isExpiring ? Theme.warning : .secondary)
		}
		.frame(width: 28, height: 28)
	}

	/// Key icon with the unused-code count; dimmed until hover when none are saved.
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
		.help(account.backupCodes.isEmpty
			? "Add backup codes"
			: "\(account.unusedBackupCodeCount) of \(account.backupCodes.count) backup codes left")
	}

	/* Inline two-step confirm instead of an alert: modal dialogs attached to a
	   transient NSPopover can dismiss the popover or get stranded behind it. */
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
						isEditing = true
					}
					.controlSize(.small)
				}
			}

			if isEditing {
				BackupCodesEditor(text: $draft)
				HStack {
					Spacer()
					Button("Cancel") { isEditing = false }
						.controlSize(.small)
					Button("Save") {
						var edited = account
						edited.setBackupCodes(from: draft)
						store.update(edited)
						isEditing = false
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

/// Multi-line monospaced input for pasted recovery codes.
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

private struct TOTPAddView: View {
	@Binding var isPresented: Bool
	/// Segment the user came from; switched to the new account's segment on save.
	@Binding var segment: TOTPSegment

	@Environment(TOTPStore.self) private var store

	@State private var input = ""
	@State private var issuer = ""
	@State private var accountName = ""
	@State private var isLocalhost = false
	/// Once the user flips the toggle, auto-detection stops overriding it.
	@State private var localhostTouched = false
	@State private var backupCodesText = ""
	@State private var algorithm: TOTPAccount.Algorithm = .sha1
	@State private var digits = AppConstants.TOTP.defaultDigits
	@State private var period = AppConstants.TOTP.defaultPeriod
	@State private var showAdvanced = false
	@State private var saveError: String?

	/// Parsed result of the current form, applied with the form's extra options.
	private var parsed: Result<TOTPAccount, any Error> {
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

	private var periodChoices: [Int] {
		Array(Set(AppConstants.TOTP.periodOptions + [period])).sorted()
	}

	private var backupCodeCount: Int {
		TOTPAccount.parseBackupCodes(backupCodesText).count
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
								input = text.trimmingCharacters(in: .whitespacesAndNewlines)
							}
						} label: {
							Label("Paste", systemImage: "doc.on.clipboard")
						}
						.controlSize(.small)
					}
					TextField("JBSW Y3DP EHPK 3PXP", text: $input, axis: .vertical)
						.textFieldStyle(.roundedBorder)
						.appFont(.body, design: .monospaced)
						.lineLimit(1...4)
						.autocorrectionDisabled()
				}

				labeledField("Issuer", placeholder: "e.g. GitHub or localhost:3000", text: $issuer)
				labeledField("Account", placeholder: "e.g. you@example.com", text: $accountName)

				HStack {
					VStack(alignment: .leading, spacing: 2) {
						Text("Localhost account")
						Text("List under Localhost instead of Others")
							.appFont(.caption)
							.foregroundStyle(Color.secondary)
					}
					Spacer()
					Toggle("", isOn: Binding(
						get: { isLocalhost },
						set: { isLocalhost = $0; localhostTouched = true }
					))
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
					BackupCodesEditor(text: $backupCodesText)
				}

				DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
					VStack(spacing: 8) {
						Picker("Algorithm", selection: $algorithm) {
							ForEach(TOTPAccount.Algorithm.allCases, id: \.self) { Text($0.rawValue).tag($0) }
						}
						Picker("Digits", selection: $digits) {
							ForEach(Array(AppConstants.TOTP.allowedDigits), id: \.self) { Text("\($0)").tag($0) }
						}
						Picker("Period", selection: $period) {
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
						.disabled((try? parsed.get()) == nil)
				}
			}
			.padding(16)
		}
		.onAppear { isLocalhost = segment == .localhost }
		.onChange(of: input) { _, newValue in
			saveError = nil
			autofillFromURI(newValue)
		}
		.onChange(of: issuer) { _, _ in detectLocalhost() }
		.onChange(of: accountName) { _, _ in detectLocalhost() }
	}

	private func labeledField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
		VStack(alignment: .leading, spacing: 4) {
			Text(title).appFont(.subheadline)
			TextField(placeholder, text: text)
				.textFieldStyle(.roundedBorder)
				.autocorrectionDisabled()
		}
	}

	/// Live code for a valid key (proves the key decodes); validation error otherwise.
	@ViewBuilder
	private var preview: some View {
		if let saveError {
			Label(saveError, systemImage: "exclamationmark.triangle.fill")
				.appFont(.caption)
				.foregroundStyle(Theme.danger)
		} else if !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
			switch parsed {
			case .success(let account):
				TimelineView(.periodic(from: .now, by: 1)) { context in
					HStack {
						Text("Current code")
							.appFont(.caption)
							.foregroundStyle(Color.secondary)
						Text(TOTPGenerator.code(for: account, at: context.date).map(TOTPGenerator.formatted) ?? "—")
							.appFont(.body, design: .monospaced)
						Spacer()
						Text("\(TOTPGenerator.secondsRemaining(for: account, at: context.date))s")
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

	/// Pre-fills labels and advanced options from a pasted otpauth:// URI so
	/// the user can review and edit them before saving.
	private func autofillFromURI(_ text: String) {
		guard text.lowercased().hasPrefix("otpauth"),
		      let account = try? TOTPAccount.parse(text) else { return }
		issuer = account.issuer
		accountName = account.accountName
		algorithm = account.algorithm
		digits = account.digits
		period = account.period
		if account.algorithm != .sha1 || account.digits != AppConstants.TOTP.defaultDigits
			|| account.period != AppConstants.TOTP.defaultPeriod {
			showAdvanced = true
		}
	}

	/// Keeps the toggle in sync with the labels until the user sets it by hand.
	private func detectLocalhost() {
		guard !localhostTouched else { return }
		isLocalhost = segment == .localhost
			|| TOTPAccount.looksLikeLocalhost(issuer)
			|| TOTPAccount.looksLikeLocalhost(accountName)
	}

	private func save() {
		do {
			let account = try parsed.get()
			try store.add(account)
			segment = account.isLocalhost ? .localhost : .others
			isPresented = false
		} catch {
			saveError = error.localizedDescription
		}
	}
}
