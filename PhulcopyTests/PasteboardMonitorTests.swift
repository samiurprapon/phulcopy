/*
 PasteboardMonitorTests.swift
 PhulcopyTests

 Each copy is reported once, never one made in Private Mode or by the app itself.
*/

import AppKit
import XCTest

@testable import Phulcopy

@MainActor
final class PasteboardMonitorTests: XCTestCase {
  /// Uses its own pasteboard. Tests call `poll()` themselves and never spin the
  /// run loop, so the timer can't interfere.
  @MainActor
  private final class Harness {
    let pasteboard = NSPasteboard.withUniqueName()
    let monitor: PasteboardMonitor
    var isPrivate: Bool
    var captured: [String] = []

    init(isPrivate: Bool = false) {
      self.isPrivate = isPrivate
      monitor = PasteboardMonitor(pasteboard: pasteboard)
    }

    func start() {
      monitor.start(
        isPrivateMode: { [unowned self] in isPrivate },
        onChange: { [unowned self] pasteboard in
          captured.append(pasteboard.string(forType: .string) ?? "")
        }
      )
    }

    func copy(_ text: String) {
      pasteboard.clearContents()
      pasteboard.setString(text, forType: .string)
    }

    func setPrivate(_ enabled: Bool) {
      isPrivate = enabled
      monitor.privateModeDidChange(enabled: enabled)
    }

    /// Stops the timer, which the run loop would keep otherwise.
    func finish() {
      monitor.privateModeDidChange(enabled: true)
      pasteboard.releaseGlobally()
    }
  }

  private func withHarness(isPrivate: Bool = false, _ body: (Harness) -> Void) {
    let harness = Harness(isPrivate: isPrivate)
    harness.start()
    body(harness)
    harness.finish()
  }

  func testEachCopyIsReportedOnce() {
    withHarness { harness in
      harness.copy("a")
      harness.monitor.poll()
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, ["a"])
    }
  }

  func testEmptyBoardDoesNotRepeatedlyReadSettingsOrMissNewCopies() {
    let board = NSPasteboard.withUniqueName()
    let monitor = PasteboardMonitor(pasteboard: board)
    defer {
      monitor.stop()
      board.releaseGlobally()
    }
    var checks = 0
    var captured = [String]()
    monitor.start(
      isPrivateMode: {
        checks += 1
        return false
      },
      onChange: { captured.append($0.string(forType: .string) ?? "") })
    board.clearContents()
    for _ in 0..<20 { monitor.poll() }
    XCTAssertLessThanOrEqual(checks, 2)
    board.clearContents()
    board.setString("ready", forType: .string)
    monitor.poll()
    XCTAssertEqual(captured, ["ready"])
  }

  func testCopyCaughtBetweenClearAndFillIsNotLost() {
    withHarness { harness in
      harness.pasteboard.clearContents()
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, [])

      harness.pasteboard.setString("slow app", forType: .string)
      harness.monitor.poll()
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, ["slow app"])
    }
  }

  func testCopyStartedInPrivateModeIsNotReportedWhenFilledLater() {
    withHarness { harness in
      harness.isPrivate = true
      harness.pasteboard.clearContents()
      harness.monitor.poll()
      harness.isPrivate = false
      harness.pasteboard.setString("secret", forType: .string)
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, [])
    }
  }

  func testOwnWriteIsNotReportedButTheNextCopyIs() {
    withHarness { harness in
      harness.monitor.markSeen(PasteboardWriter(pasteboard: harness.pasteboard).writeText("own"))
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, [])

      harness.copy("other")
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, ["other"])
    }
  }

  func testCopyMadeInPrivateModeIsNeverReported() {
    withHarness { harness in
      harness.setPrivate(true)
      XCTAssertFalse(harness.monitor.isPolling)
      harness.copy("secret")

      harness.setPrivate(false)
      XCTAssertTrue(harness.monitor.isPolling)
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, [])

      harness.copy("later")
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, ["later"])
    }
  }

  func testLaunchInPrivateModeDoesNotPoll() {
    withHarness(isPrivate: true) { harness in
      XCTAssertFalse(harness.monitor.isPolling)
    }
  }

  func testGoingAwayCatchesTheLastCopyAndStopsPolling() {
    withHarness { harness in
      harness.copy("just before")
      harness.monitor.setAway(true, for: .displayAsleep)
      XCTAssertEqual(harness.captured, ["just before"])
      XCTAssertFalse(harness.monitor.isPolling)
    }
  }

  func testReturningReportsTheLatestCopyMadeWhileAway() {
    withHarness { harness in
      harness.monitor.setAway(true, for: .displayAsleep)
      harness.copy("first")
      harness.copy("latest")
      harness.monitor.setAway(false, for: .displayAsleep)
      XCTAssertEqual(harness.captured, ["latest"])
      XCTAssertTrue(harness.monitor.isPolling)
    }
  }

  func testPollingWaitsForBothAwayReasonsToEnd() {
    withHarness { harness in
      harness.monitor.setAway(true, for: .displayAsleep)
      harness.monitor.setAway(true, for: .otherUserActive)
      harness.monitor.setAway(false, for: .displayAsleep)
      XCTAssertFalse(harness.monitor.isPolling)
      harness.monitor.setAway(false, for: .otherUserActive)
      XCTAssertTrue(harness.monitor.isPolling)
    }
  }

  func testReturningInPrivateModeReportsNothing() {
    withHarness { harness in
      harness.setPrivate(true)
      harness.monitor.setAway(true, for: .displayAsleep)
      harness.copy("secret")
      harness.monitor.setAway(false, for: .displayAsleep)
      XCTAssertEqual(harness.captured, [])
      XCTAssertFalse(harness.monitor.isPolling)
    }
  }

  func testLeavingPrivateModeWhileAwayWaitsForReturn() {
    withHarness { harness in
      harness.setPrivate(true)
      harness.copy("secret")
      harness.monitor.setAway(true, for: .otherUserActive)
      harness.setPrivate(false)
      XCTAssertFalse(harness.monitor.isPolling)

      harness.monitor.setAway(false, for: .otherUserActive)
      XCTAssertTrue(harness.monitor.isPolling)
      XCTAssertEqual(harness.captured, [])
    }
  }

  func testPollIgnoresCopyWhenPrivateModeFlagIsAlreadyOn() {
    withHarness { harness in
      // Flag flips in UserDefaults before `privateModeChanged` pauses the timer.
      harness.isPrivate = true
      harness.copy("secret")
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, [])

      harness.isPrivate = false
      harness.monitor.poll()
      XCTAssertEqual(harness.captured, [])
    }
  }
}
