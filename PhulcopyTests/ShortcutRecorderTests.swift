/*
	ShortcutRecorderTests.swift
	PhulcopyTests

	Recording must always end, and must claim ⌘ key equivalents.
*/

import AppKit
import Carbon.HIToolbox
import XCTest

@testable import Phulcopy

@MainActor
final class ShortcutRecorderTests: XCTestCase {
  private func makeRecordingView() -> (NSWindow, RecorderView) {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
      styleMask: .borderless, backing: .buffered, defer: true
    )
    window.isReleasedWhenClosed = false
    let view = RecorderView(frame: NSRect(x: 0, y: 0, width: 50, height: 20))
    window.contentView?.addSubview(view)
    view.mouseDown(with: NSEvent())
    return (window, view)
  }

  /// Collects the recording notifications AppDelegate relies on.
  private func recordingStates(during work: () -> Void) -> [Bool] {
    // Unsafe is fine: with `queue: nil` the observer runs synchronously on
    // the posting thread, which is the main thread here.
    nonisolated(unsafe) var states: [Bool] = []
    let token = NotificationCenter.default.addObserver(
      forName: AppConstants.Notifications.shortcutRecordingChanged, object: nil, queue: nil
    ) { note in
      if let state = note.userInfo?[AppConstants.Notifications.recordingKey] as? Bool {
        states.append(state)
      }
    }
    defer { NotificationCenter.default.removeObserver(token) }
    work()
    return states
  }

  func testRemovingViewEndsRecording() {
    let states = recordingStates {
      let (_, view) = makeRecordingView()
      view.removeFromSuperview()
    }
    XCTAssertEqual(states, [true, false])
  }

  func testWindowLosingKeyEndsRecording() {
    let states = recordingStates {
      let (window, _) = makeRecordingView()
      NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
    }
    XCTAssertEqual(states, [true, false])
  }

  func testCommandKeyEquivalentIsRecorded() throws {
    let (_, view) = makeRecordingView()
    var recorded: (Int, Int)?
    view.onRecord = { keyCode, modifiers, _ in recorded = (keyCode, modifiers) }
    let event = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
        windowNumber: 0, context: nil, characters: "q", charactersIgnoringModifiers: "q",
        isARepeat: false, keyCode: UInt16(kVK_ANSI_Q)
      ))

    XCTAssertTrue(view.performKeyEquivalent(with: event))
    XCTAssertEqual(recorded?.0, kVK_ANSI_Q)
    XCTAssertEqual(recorded?.1, cmdKey)
    XCTAssertFalse(view.performKeyEquivalent(with: event), "Recording ended; the event must pass through")
  }

  func testDisabledRecorderIgnoresMouseDown() {
    let states = recordingStates {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
        styleMask: .borderless, backing: .buffered, defer: true
      )
      window.isReleasedWhenClosed = false
      let view = RecorderView(frame: NSRect(x: 0, y: 0, width: 50, height: 20))
      view.isEnabled = false
      window.contentView?.addSubview(view)
      view.mouseDown(with: NSEvent())
    }
    XCTAssertEqual(states, [])
  }

  func testDisablingWhileRecordingEndsRecording() {
    let states = recordingStates {
      let (_, view) = makeRecordingView()
      view.isEnabled = false
    }
    XCTAssertEqual(states, [true, false])
  }

  func testMouseDownWithoutWindowDoesNotStartRecording() {
    let states = recordingStates {
      let view = RecorderView(frame: NSRect(x: 0, y: 0, width: 50, height: 20))
      view.mouseDown(with: NSEvent())
    }
    XCTAssertEqual(states, [])
  }
}
