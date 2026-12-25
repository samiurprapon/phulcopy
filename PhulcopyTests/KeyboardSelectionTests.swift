/*
 KeyboardSelectionTests.swift
 PhulcopyTests

 Search reconciliation and wrap-around navigation across lazily loaded rows.
*/

import XCTest

@testable import Phulcopy

final class KeyboardSelectionTests: XCTestCase {
  func testReturnCannotActivatePreviousSelectionDuringSearch() {
    let old = ClipboardItem(content: "old", timestamp: .now)
    let selection = ListSelectionState(selectedId: old.id)
    XCTAssertNil(selection.itemForActivation(in: [old], searchPending: true))
    XCTAssertEqual(selection.itemForActivation(in: [old], searchPending: false), old)
  }

  private func ids(_ count: Int) -> [UUID] {
    (0..<count).map { _ in UUID() }
  }

  func testSearchQueryChangeSelectsFirstMatchWhenOldSelectionFilteredOut() {
    let items = ids(5)
    var state = ListSelectionState(selectedId: items[0], visibleCount: 25)

    let filtered = [items[3], items[4]]
    let selected = state.reconcile(with: filtered, preferFirst: true)

    XCTAssertEqual(selected, items[3])
    XCTAssertEqual(state.selectedId, items[3])
  }

  func testSearchResultDropsRemovedSelectionAndFallsBackToFirst() {
    let items = ids(4)
    var state = ListSelectionState(selectedId: items[1], visibleCount: 25)

    let selected = state.reconcile(with: [items[2], items[3]], preferFirst: false)

    XCTAssertEqual(selected, items[2])
    XCTAssertEqual(state.selectedId, items[2])
  }

  func testEmptySearchResultsClearsSelection() {
    let items = ids(2)
    var state = ListSelectionState(selectedId: items[0], visibleCount: 25)

    XCTAssertNil(state.reconcile(with: [], preferFirst: true))
    XCTAssertNil(state.selectedId)
  }

  func testUpArrowFromFirstItemWrapsToTrueLastItemAndExpandsVisibleCount() {
    let items = ids(50)
    var state = ListSelectionState(selectedId: items[0], visibleCount: 25)

    let selected = state.move(by: -1, in: items)

    XCTAssertEqual(selected, items[49])
    XCTAssertEqual(state.selectedId, items[49])
    XCTAssertGreaterThanOrEqual(state.visibleCount, 50)
  }

  func testDownArrowPastChunkBoundaryExpandsVisibleCount() {
    let items = ids(40)
    var state = ListSelectionState(selectedId: items[24], visibleCount: 25)

    let selected = state.move(by: 1, in: items)

    XCTAssertEqual(selected, items[25])
    XCTAssertGreaterThanOrEqual(state.visibleCount, 26)
  }
}
