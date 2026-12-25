/*
 SingleShotTimerTests.swift
 PhulcopyTests

 Rescheduling or cancelling a single-shot timer must cancel earlier callbacks
 and invalidate stale generations.
*/

import XCTest

@testable import Phulcopy

@MainActor
final class SingleShotTimerTests: XCTestCase {
  func testReschedulingCancelsPreviousCallback() async throws {
    let timer = SingleShotTimer()
    var fired: [String] = []

    timer.schedule(after: .milliseconds(60)) { fired.append("first") }
    try await Task.sleep(for: .milliseconds(25))
    timer.schedule(after: .milliseconds(80)) { fired.append("second") }

    // Past the first deadline, before the second.
    try await Task.sleep(for: .milliseconds(55))
    XCTAssertEqual(fired, [], "First timer must be cancelled and must not hide the second message early")

    try await Task.sleep(for: .milliseconds(60))
    XCTAssertEqual(fired, ["second"])
  }

  func testCancelStopsArmedCallbackAndBumpsGeneration() async throws {
    let timer = SingleShotTimer()
    var fired = false

    let gen = timer.schedule(after: .milliseconds(50)) { fired = true }
    XCTAssertTrue(timer.isArmed)
    XCTAssertEqual(timer.generation, gen)

    timer.cancel()
    XCTAssertFalse(timer.isArmed)
    XCTAssertNotEqual(timer.generation, gen)

    try await Task.sleep(for: .milliseconds(100))
    XCTAssertFalse(fired)
  }
}
