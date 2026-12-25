/*
 HostWindow.swift
 Phulcopy

 Identifies which of the two windows hosts a MainView instance.
*/

import SwiftUI

/// Both instances stay alive while hidden, so visibility notifications name the
/// host and each instance ignores the other's.
nonisolated enum HostWindow: Equatable, Sendable {
  case popover
  case shortcut
}

extension EnvironmentValues {
  @Entry var hostWindow: HostWindow = .popover
}
