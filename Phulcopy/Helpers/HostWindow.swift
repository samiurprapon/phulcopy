/*
 HostWindow.swift
 Phulcopy

 Identifies which of the two windows hosts a MainView instance.
*/

import SwiftUI

/// Both instances stay alive while hidden, so visibility notifications carry
/// the host and each instance ignores the other's.
enum HostWindow {
	case popover
	case shortcut
}

extension EnvironmentValues {
	@Entry var hostWindow: HostWindow = .popover
}
