/*
	GlobalShortcutManager.swift
	Phulcopy

	Registers the user-chosen global hot key via Carbon RegisterEventHotKey.
*/

import Carbon.HIToolbox
import Foundation

/// Uses Carbon because it is the only public API that consumes a keystroke
/// system-wide without a permission or entitlement; `NSEvent` global monitors only
/// observe. Reads the combination from UserDefaults when registering.
final class GlobalShortcutManager {
  // Here rather than in `AppConstants`, which would otherwise need Carbon.
  static let defaultKeyCode = Int(kVK_ANSI_C)
  static let defaultModifiers = Int(optionKey)
  static let defaultLabel = "⌥ + C"

  // Unsafe only for the nonisolated `deinit`; all other access is on the main actor.
  private nonisolated(unsafe) var hotKeyRef: EventHotKeyRef?
  private nonisolated(unsafe) let handlerRef: EventHandlerRef?

  init() {
    // The handler works for any combination, so it is installed only once.
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    var ref: EventHandlerRef?
    let status = withUnsafePointer(to: &spec) { specPtr in
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, _, _ in
          // A C callback can't capture context, so post a notification instead.
          DispatchQueue.main.async {
            NotificationCenter.default.post(
              name: AppConstants.Notifications.globalShortcutPressed,
              object: nil)
          }
          return noErr
        },
        1, specPtr, nil, &ref)
    }
    handlerRef = (status == noErr) ? ref : nil
  }

  func setRegistration(_ active: Bool) {
    if let hotKeyRef {
      UnregisterEventHotKey(hotKeyRef)
      self.hotKeyRef = nil
    }
    if active {
      register()
    }
  }

  /// Whether an enabled macOS shortcut (Spotlight, screenshots, …) uses the
  /// combination. Can't detect other apps' hot keys: Carbon lets several apps
  /// register the same one.
  static func isReservedBySystem(keyCode: Int, modifiers: Int) -> Bool {
    var list: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&list) == noErr,
      let entries = list?.takeRetainedValue() as? [[String: Any]]
    else { return false }
    // Function and arrow key entries can also carry an fn bit.
    let mask = cmdKey | shiftKey | optionKey | controlKey
    return entries.contains { entry in
      guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
        entry[kHISymbolicHotKeyCode as String] as? Int == keyCode,
        let entryModifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int
      else { return false }
      return entryModifiers & mask == modifiers & mask
    }
  }

  private func register() {
    // Without the handler, a registered hot key would swallow the keys and do nothing.
    guard handlerRef != nil else { return }

    let defaults = UserDefaults.standard
    let keyCode = UInt32(defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutKeyCode))
    let modifiers = UInt32(defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutModifiers))

    // Never register a bare key. Key code 0 is the A key, so it can't mean "unset".
    guard modifiers != 0 else { return }

    // `RegisterEventHotKey` succeeds even for combinations macOS reserves.
    guard !Self.isReservedBySystem(keyCode: Int(keyCode), modifiers: Int(modifiers)) else {
      NotificationCenter.default.post(name: AppConstants.Notifications.globalShortcutConflict, object: nil)
      return
    }

    let id = EventHotKeyID(signature: 0x5048_554C /* 'PHUL' */, id: 1)
    var ref: EventHotKeyRef?
    guard RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr else {
      NotificationCenter.default.post(name: AppConstants.Notifications.globalShortcutConflict, object: nil)
      return
    }
    hotKeyRef = ref
  }

  deinit {
    if let handlerRef { RemoveEventHandler(handlerRef) }
    if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
  }
}
