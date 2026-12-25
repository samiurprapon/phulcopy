/*
 TestEnvironment.swift
 Phulcopy

 Detects unit-test runs, which are hosted inside the real app.
*/

import Foundation

nonisolated enum TestEnvironment {
  /// Unit tests share the user's container, so the host app must not touch
  /// stored data, the pasteboard or the global hot key while they run.
  static let isActive =
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
}
