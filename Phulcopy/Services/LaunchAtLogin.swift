/*
 LaunchAtLogin.swift
 Phulcopy

 Registers the app as a macOS login item.
*/

import ServiceManagement

/// macOS owns this state (the user can change it in System Settings), so it is
/// always read live and never mirrored in UserDefaults.
enum LaunchAtLogin {
  /// True once registered, including while macOS awaits the user's approval.
  static var isRegistered: Bool {
    let status = SMAppService.mainApp.status
    return status == .enabled || status == .requiresApproval
  }

  static var needsApproval: Bool {
    SMAppService.mainApp.status == .requiresApproval
  }

  static func setRegistered(_ registered: Bool) throws {
    if registered {
      try SMAppService.mainApp.register()
    } else {
      try SMAppService.mainApp.unregister()
    }
  }

  static func openSystemSettings() {
    SMAppService.openSystemSettingsLoginItems()
  }
}
