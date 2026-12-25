/*
	ShortcutRecorderView.swift
	Phulcopy

	Settings control that records a global shortcut key combination.
*/

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Invisible view that captures the keys; `ShortcutRecorderField` draws the control.
final class RecorderView: NSView {
  var onRecord: ((_ keyCode: Int, _ modifiers: Int, _ label: String) -> Void)?
  var onRecordingChange: ((Bool) -> Void)?
  var isEnabled = true {
    didSet {
      guard oldValue != isEnabled else { return }
      if !isEnabled {
        recording = false
        if window?.firstResponder === self {
          window?.makeFirstResponder(nil)
        }
      }
      window?.invalidateCursorRects(for: self)
    }
  }

  // Posted here because SwiftUI skips `onChange` for a removed view. If `AppDelegate`
  // misses the end of recording, the global hot key stays unregistered.
  private var recording = false {
    didSet {
      guard oldValue != recording else { return }
      NotificationCenter.default.post(
        name: AppConstants.Notifications.shortcutRecordingChanged,
        object: nil,
        userInfo: [AppConstants.Notifications.recordingKey: recording]
      )
      onRecordingChange?(recording)
    }
  }

  override var acceptsFirstResponder: Bool { isEnabled }

  override func resetCursorRects() {
    if isEnabled {
      addCursorRect(bounds, cursor: .pointingHand)
    }
  }

  override func mouseDown(with event: NSEvent) {
    guard isEnabled, window?.makeFirstResponder(self) == true else { return }
    recording = true
  }

  /// Esc or another responder taking focus cancels without saving.
  override func resignFirstResponder() -> Bool {
    recording = false
    return true
  }

  // AppKit doesn't call `resignFirstResponder` when the window is ordered out or the
  // view is removed, so both are handled here.
  override func viewWillMove(toWindow newWindow: NSWindow?) {
    super.viewWillMove(toWindow: newWindow)
    if let window {
      NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
    }
    if let newWindow {
      NotificationCenter.default.addObserver(
        self,
        selector: #selector(windowDidResignKey),
        name: NSWindow.didResignKeyNotification,
        object: newWindow
      )
    }
    recording = false
  }

  @objc private func windowDidResignKey() {
    recording = false
  }

  /// ⌘ combinations arrive here before `keyDown`. Claim them, or recording ⌘Q quits
  /// the app: the shortest recording session ever.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard recording, event.type == .keyDown else {
      return super.performKeyEquivalent(with: event)
    }
    keyDown(with: event)
    return true
  }

  override func keyDown(with event: NSEvent) {
    guard recording else { return super.keyDown(with: event) }

    if event.keyCode == UInt16(kVK_Escape) {
      window?.makeFirstResponder(nil)
      return
    }

    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

    // ⇧ alone isn't enough, because it is part of normal typing.
    guard flags.contains(.command) || flags.contains(.option) || flags.contains(.control) else {
      NSSound.beep()
      return
    }

    let carbon = Self.carbonFlags(flags)
    onRecord?(
      Int(event.keyCode), Int(carbon), Self.label(keyCode: event.keyCode, carbonFlags: carbon, event: event))
    window?.makeFirstResponder(nil)
  }

  // MARK: - Key Interpretation

  /// AppKit and Carbon use different modifier bits.
  private static func carbonFlags(_ flags: NSEvent.ModifierFlags) -> UInt32 {
    var carbon: UInt32 = 0
    if flags.contains(.command) { carbon |= UInt32(cmdKey) }
    if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
    if flags.contains(.option) { carbon |= UInt32(optionKey) }
    if flags.contains(.control) { carbon |= UInt32(controlKey) }
    return carbon
  }

  private static let specialSymbols: [UInt16: String] = [
    UInt16(kVK_Space): "Space",
    UInt16(kVK_Return): "↩",
    UInt16(kVK_Tab): "⇥",
    UInt16(kVK_Delete): "⌫",
    UInt16(kVK_ForwardDelete): "⌦",
    UInt16(kVK_LeftArrow): "←",
    UInt16(kVK_RightArrow): "→",
    UInt16(kVK_DownArrow): "↓",
    UInt16(kVK_UpArrow): "↑",
    UInt16(kVK_Home): "↖",
    UInt16(kVK_End): "↘",
    UInt16(kVK_PageUp): "⇞",
    UInt16(kVK_PageDown): "⇟",
    UInt16(kVK_F1): "F1",
    UInt16(kVK_F2): "F2",
    UInt16(kVK_F3): "F3",
    UInt16(kVK_F4): "F4",
    UInt16(kVK_F5): "F5",
    UInt16(kVK_F6): "F6",
    UInt16(kVK_F7): "F7",
    UInt16(kVK_F8): "F8",
    UInt16(kVK_F9): "F9",
    UInt16(kVK_F10): "F10",
    UInt16(kVK_F11): "F11",
    UInt16(kVK_F12): "F12",
  ]

  /// Modifiers in the macOS order ⌃⌥⇧⌘, then the key.
  private static func label(keyCode: UInt16, carbonFlags: UInt32, event: NSEvent) -> String {
    var parts: [String] = []
    if carbonFlags & UInt32(controlKey) != 0 { parts.append("⌃") }
    if carbonFlags & UInt32(optionKey) != 0 { parts.append("⌥") }
    if carbonFlags & UInt32(shiftKey) != 0 { parts.append("⇧") }
    if carbonFlags & UInt32(cmdKey) != 0 { parts.append("⌘") }
    parts.append(keySymbol(keyCode: keyCode, event: event))
    return parts.joined(separator: " + ")
  }

  private static func keySymbol(keyCode: UInt16, event: NSEvent) -> String {
    if let special = specialSymbols[keyCode] { return special }
    // Names the key in the user's keyboard layout, so no key code table is needed.
    if let ch = event.charactersIgnoringModifiers?.first,
      !ch.unicodeScalars.allSatisfy({ CharacterSet.controlCharacters.contains($0) })
    {
      return String(ch).uppercased()
    }
    return "Key \(keyCode)"
  }
}

struct ShortcutRecorder: NSViewRepresentable {
  @Binding var isRecording: Bool
  let onRecord: (Int, Int, String) -> Void

  func makeNSView(context: Context) -> RecorderView {
    let view = RecorderView()
    view.isEnabled = context.environment.isEnabled
    view.onRecord = onRecord
    // Deferred: the change can fire while SwiftUI is removing the view.
    view.onRecordingChange = { recording in
      DispatchQueue.main.async { isRecording = recording }
    }
    return view
  }

  func updateNSView(_ nsView: RecorderView, context: Context) {
    nsView.isEnabled = context.environment.isEnabled
    nsView.onRecord = onRecord
  }
}

struct ShortcutRecorderField: View {
  let label: String
  let onRecord: (Int, Int, String) -> Void
  @State private var isRecording = false
  @Environment(\.themeAccent) private var accent
  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    ShortcutRecorder(isRecording: $isRecording, onRecord: onRecord)
      .frame(width: 140, height: 28)
      .background(
        RoundedRectangle(cornerRadius: Theme.Radius.small)
          .fill(Theme.inputBackground)
      )
      .overlay(
        Text(isRecording ? "Recording…" : label)
          .font(.callout.weight(.medium))
          .monospaced()
          .foregroundStyle(isRecording ? Theme.danger : .primary)
          .allowsHitTesting(false)
      )
      .overlay(
        RoundedRectangle(cornerRadius: Theme.Radius.small)
          .strokeBorder(
            isRecording ? accent : Theme.cardStroke,
            lineWidth: isRecording ? 1.5 : 0.5
          )
      )
      .opacity(isEnabled ? 1.0 : 0.5)
  }
}
