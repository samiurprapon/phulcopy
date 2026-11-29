/*
	GlobalShortcutManager.swift
	Phulcopy

	Registers the user-chosen global hot key via Carbon RegisterEventHotKey.
*/

import Carbon.HIToolbox
import Foundation

/// Owns the global hot key. Carbon is the only public API that consumes
/// keystrokes system-wide with no accessibility permission and no entitlement;
/// NSEvent global monitors observe but never consume. The combination is read
/// from UserDefaults at registration time, so any change re-registers.
/// Used only from AppDelegate on the main thread.
final class GlobalShortcutManager {
	/// Seeds for UserDefaults; keeping them here leaves AppConstants
	/// Carbon-free. The stored label avoids a keyCode→glyph table on display.
	static let defaultKeyCode = Int(kVK_ANSI_C)
	static let defaultModifiers = Int(optionKey)
	static let defaultLabel = "⌥ + C"

	// Unsafe only so the nonisolated `deinit` can release them; every other
	// access is on the main actor.
	private nonisolated(unsafe) var hotKeyRef: EventHotKeyRef?
	private nonisolated(unsafe) let handlerRef: EventHandlerRef?

	init() {
		// The press handler is combination-independent, so it is installed once
		// here; re-registrations only swap the hot key itself.
		var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
		var ref: EventHandlerRef?
		let status = withUnsafePointer(to: &spec) { specPtr in
			InstallEventHandler(
				GetApplicationEventTarget(),
				{ _, _, _ in
					// C callback cannot capture context, so hop to main and post;
					// AppDelegate observes this notification like dismissPopover.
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
		// Always drop any existing hot key: a combination change must release
		// the old one, and a repeat apply is an idempotent blip.
		if let hotKeyRef {
			UnregisterEventHotKey(hotKeyRef)
			self.hotKeyRef = nil
		}
		if active {
			register()
		}
	}

	/// True when an enabled macOS shortcut (Spotlight, screenshots, …) uses the
	/// combination. Other apps' hot keys are not detectable: Carbon lets several
	/// apps register the same one.
	static func isReservedBySystem(keyCode: Int, modifiers: Int) -> Bool {
		var list: Unmanaged<CFArray>?
		guard CopySymbolicHotKeys(&list) == noErr,
		      let entries = list?.takeRetainedValue() as? [[String: Any]] else { return false }
		// Function and arrow key entries can also carry an fn bit.
		let mask = cmdKey | shiftKey | optionKey | controlKey
		return entries.contains { entry in
			guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
			      entry[kHISymbolicHotKeyCode as String] as? Int == keyCode,
			      let entryModifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return false }
			return entryModifiers & mask == modifiers & mask
		}
	}

	private func register() {
		// Without the press handler a registered hot key would be consumed but
		// never fire — nothing to do when its install failed.
		guard handlerRef != nil else { return }

		let defaults = UserDefaults.standard
		let keyCode = UInt32(defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutKeyCode))
		let modifiers = UInt32(defaults.integer(forKey: AppConstants.UserDefaultsKeys.globalShortcutModifiers))

		// A nonzero modifier enforces the two-key minimum no matter what is
		// in defaults (keyCode 0 is the A key and valid on its own).
		guard modifiers != 0 else { return }

		// `RegisterEventHotKey` succeeds even for combinations macOS reserves,
		// so those must be rejected explicitly.
		guard !Self.isReservedBySystem(keyCode: Int(keyCode), modifiers: Int(modifiers)) else {
			NotificationCenter.default.post(name: AppConstants.Notifications.globalShortcutConflict, object: nil)
			return
		}

		let id = EventHotKeyID(signature: 0x5048554C /* 'PHUL' */, id: 1)
		var ref: EventHotKeyRef?
		guard RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr else {
			NotificationCenter.default.post(name: AppConstants.Notifications.globalShortcutConflict, object: nil)
			return
		}
		hotKeyRef = ref
	}

	deinit {
		// Best effort; the OS reclaims hot keys when the process exits anyway.
		if let handlerRef { RemoveEventHandler(handlerRef) }
		if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
	}
}
