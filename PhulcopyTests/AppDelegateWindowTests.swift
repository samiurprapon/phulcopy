/*
 AppDelegateWindowTests.swift
 PhulcopyTests

 Shortcut window visibility, positioning, resizing, and auto-paste guards.
*/

import AppKit
import XCTest

@testable import Phulcopy

@MainActor
final class AppDelegateWindowTests: XCTestCase {
  func testClosingShortcutWindowImmediatelyAfterShowNeverPostsVisibleTrue() async throws {
    let delegate = AppDelegate()
    nonisolated(unsafe) var shortcutVisibilities: [Bool] = []
    let token = NotificationCenter.default.addObserver(
      forName: AppConstants.Notifications.popoverVisibilityChanged,
      object: nil,
      queue: nil
    ) { note in
      guard note.userInfo?[AppConstants.Notifications.hostKey] as? HostWindow == .shortcut,
        let visible = note.userInfo?[AppConstants.Notifications.visibilityKey] as? Bool
      else { return }
      shortcutVisibilities.append(visible)
    }
    defer {
      NotificationCenter.default.removeObserver(token)
      delegate.dismissPopover()
    }

    delegate.showShortcutWindow()
    delegate.closeShortcutWindow()

    // Let the deferred visibility dispatch from `showShortcutWindow()` drain.
    try await Task.sleep(for: .milliseconds(50))

    XCTAssertEqual(
      shortcutVisibilities, [false],
      "Closing before the deferred visibility post must not leave the hidden window marked visible")
  }

  func testShortcutWindowOriginStaysAboveDockWhenCursorIsOverDock() {
    let visible = NSRect(x: 0, y: 70, width: 1440, height: 800)
    let size = NSSize(width: 440, height: 520)
    let origin = AppDelegate.shortcutWindowOrigin(
      size: size,
      mouse: NSPoint(x: 700, y: 20),
      visibleFrame: visible
    )
    XCTAssertGreaterThanOrEqual(origin.y, visible.minY)
    XCTAssertLessThanOrEqual(origin.y + size.height, visible.maxY)
    XCTAssertGreaterThanOrEqual(origin.x, visible.minX)
    XCTAssertLessThanOrEqual(origin.x + size.width, visible.maxX)
  }

  func testResizedShortcutWindowFrameClampsInsideVisibleFrame() {
    let visible = NSRect(x: 0, y: 70, width: 1440, height: 800)
    let current = NSRect(x: 20, y: 80, width: 440, height: 520)
    let grown = AppDelegate.resizedShortcutWindowFrame(
      current: current,
      newSize: NSSize(width: 600, height: 700),
      visibleFrame: visible
    )
    XCTAssertGreaterThanOrEqual(grown.minX, visible.minX)
    XCTAssertGreaterThanOrEqual(grown.minY, visible.minY)
    XCTAssertLessThanOrEqual(grown.maxX, visible.maxX)
    XCTAssertLessThanOrEqual(grown.maxY, visible.maxY)
    XCTAssertEqual(grown.size, NSSize(width: 600, height: 700))
  }

  func testHiddenShortcutWindowReceivesNewSizeBeforeNextShow() {
    let defaults = UserDefaults.standard
    let savedW = defaults.object(forKey: AppConstants.UserDefaultsKeys.popoverWidth)
    let savedH = defaults.object(forKey: AppConstants.UserDefaultsKeys.popoverHeight)
    defer {
      if let savedW {
        defaults.set(savedW, forKey: AppConstants.UserDefaultsKeys.popoverWidth)
      } else {
        defaults.removeObject(forKey: AppConstants.UserDefaultsKeys.popoverWidth)
      }
      if let savedH {
        defaults.set(savedH, forKey: AppConstants.UserDefaultsKeys.popoverHeight)
      } else {
        defaults.removeObject(forKey: AppConstants.UserDefaultsKeys.popoverHeight)
      }
    }

    defaults.set(440, forKey: AppConstants.UserDefaultsKeys.popoverWidth)
    defaults.set(520, forKey: AppConstants.UserDefaultsKeys.popoverHeight)

    let delegate = AppDelegate()
    defer { delegate.dismissPopover() }

    delegate.showShortcutWindow()
    delegate.closeShortcutWindow()

    defaults.set(600, forKey: AppConstants.UserDefaultsKeys.popoverWidth)
    defaults.set(680, forKey: AppConstants.UserDefaultsKeys.popoverHeight)
    delegate.handleWindowSizeChange()

    XCTAssertEqual(delegate.shortcutWindowSize, NSSize(width: 600, height: 680))
  }

  func testPasteWaitActionAbortsWhenRetriesExhaustedWithoutBecomingFrontmost() {
    XCTAssertEqual(
      AppDelegate.pasteWaitAction(isTerminated: false, isFrontmost: true, remainingAttempts: 0),
      .paste
    )
    XCTAssertEqual(
      AppDelegate.pasteWaitAction(isTerminated: false, isFrontmost: false, remainingAttempts: 3),
      .retry
    )
    XCTAssertEqual(
      AppDelegate.pasteWaitAction(isTerminated: false, isFrontmost: false, remainingAttempts: 0),
      .abort
    )
    XCTAssertEqual(
      AppDelegate.pasteWaitAction(isTerminated: true, isFrontmost: true, remainingAttempts: 5),
      .abort
    )
  }

  func testResolvePasteTargetFallsBackToPopoverPreviousAppWhenSelfIsFrontmost() {
    let current = NSRunningApplication.current
    let other = NSWorkspace.shared.runningApplications.first {
      $0.processIdentifier != current.processIdentifier && $0.activationPolicy == .regular
    }
    XCTAssertEqual(
      AppDelegate.resolvePasteTarget(
        frontmost: current,
        currentPID: current.processIdentifier,
        existingTarget: nil,
        popoverPrevious: other
      ),
      other
    )
    XCTAssertEqual(
      AppDelegate.resolvePasteTarget(
        frontmost: other,
        currentPID: current.processIdentifier,
        existingTarget: nil,
        popoverPrevious: nil
      ),
      other
    )
  }
}
