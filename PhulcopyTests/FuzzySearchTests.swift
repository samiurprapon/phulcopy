/*
 FuzzySearchTests.swift
 PhulcopyTests

 Ordering rules of the shared fuzzy filter: relevance ranking, tie-breaking,
 empty-query passthrough, and limiting.
*/

import XCTest

@testable import Phulcopy

final class FuzzySearchTests: XCTestCase {
  private let items = ["clipboard manager", "Favorites", "fav food", "not a match"]

  func testEmptyQueryReturnsItemsUnchanged() {
    XCTAssertEqual(fuzzyFilter(items, query: "", text: { $0 }), items)
    XCTAssertEqual(fuzzyFilter(items, query: "   ", text: { $0 }), items)
  }

  func testEmptyQueryAppliesLimitOnly() {
    XCTAssertEqual(fuzzyFilter(items, query: "", limit: 2, text: { $0 }), Array(items.prefix(2)))
  }

  func testNonMatchesDropped() {
    let result = fuzzyFilter(items, query: "fav", text: { $0 })
    XCTAssertEqual(result.count, 2)
    XCTAssertTrue(result.contains("Favorites"))
    XCTAssertTrue(result.contains("fav food"))
  }

  func testExactMatchRanksFirst() {
    XCTAssertEqual(fuzzyFilter(["fav food", "Favorites", "fav"], query: "fav", text: { $0 }).first, "fav")
  }

  func testConsecutiveRunBeatsScatteredMatch() {
    let result = fuzzyFilter(["f a v", "fav"], query: "fav", text: { $0 })
    XCTAssertEqual(result.first, "fav")
  }

  func testTiesKeepInputOrder() {
    let tied = ["Favorites", "favorites"]
    XCTAssertEqual(fuzzyFilter(tied, query: "FAV", text: { $0 }), tied)
  }

  func testSubsequenceMustBeOrdered() {
    XCTAssertTrue(fuzzyFilter(["fav"], query: "vaf", text: { $0 }).isEmpty)
  }

  func testLongerThanCandidateFails() {
    XCTAssertTrue(fuzzyFilter(["fav"], query: "favorites", text: { $0 }).isEmpty)
  }

  func testLimitAppliedAfterFiltering() {
    let many = ["fav 1", "fav 2", "fav 3", "nope"]
    XCTAssertEqual(fuzzyFilter(many, query: "fav", limit: 2, text: { $0 }).count, 2)
  }

  func testGenericFormUsesTextKeyPath() {
    let result = fuzzyFilter([1, 22, 333], query: "33", text: { String($0) })
    XCTAssertEqual(result, [333])
  }

  func testMatchIdsRankLikeFilter() async {
    let clippings = items.map { ClipboardItem(content: $0, timestamp: Date()) }
    let expected = fuzzyFilter(clippings, query: "fav", text: \.content).map(\.id)
    let ids = await fuzzyMatchIds(clippings, query: "fav")
    XCTAssertEqual(ids, expected)
    XCTAssertEqual(ids?.count, 2)
  }

  func testCancelledMatchReturnsNil() async {
    let clippings = items.map { ClipboardItem(content: $0, timestamp: Date()) }
    let search = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return await fuzzyMatchIds(clippings, query: "fav")
    }
    let ids = await search.value
    XCTAssertNil(ids)
  }

  func testASCIIOptimizationPreservesUnicodeAndBoundaryScoring() {
    let candidates = ["xABC", "x-abc", "é abc", "ＡＢＣ", "abc", "a\r\nbc"]
    XCTAssertEqual(
      fuzzyFilter(candidates, query: "abc", text: { $0 }),
      ["abc", "x-abc", "é abc", "xABC", "a\r\nbc"])
    XCTAssertTrue(fuzzyFilter(["a\u{301}bc"], query: "abc", text: { $0 }).isEmpty)
  }

  func testContainedTextBeatsScatteredLetters() {
    XCTAssertEqual(
      fuzzyFilter(["cute animals today", "call a taxi", "my cat"], query: "cat", text: { $0 }).first, "my cat")
    XCTAssertEqual(
      fuzzyFilter(
        ["The one time only kitchen", "a long note that ends with the github token"], query: "token", text: { $0 }
      ).first, "a long note that ends with the github token")
  }

  func testWholeWordBeatsWordStartBeatsInsideWord() {
    XCTAssertEqual(
      fuzzyFilter(["concat", "category", "a cat here"], query: "cat", text: { $0 }),
      ["a cat here", "category", "concat"])
    // The best occurrence counts, not the first. Same rules outside ASCII.
    XCTAssertEqual(
      fuzzyFilter(["category", "concat é cat"], query: "cat", text: { $0 }), ["concat é cat", "category"])
  }

  func testOverlappingPrefixIsStillFound() {
    XCTAssertEqual(fuzzyFilter(["xaabaabaac"], query: "aabaac", text: { $0 }).count, 1)
    XCTAssertEqual(
      fuzzyFilter(["a-a-b-----", "xaaab"], query: "aab", text: { $0 }).first, "xaaab")
  }

  func testLettersSpreadAcrossLongTextDoNotMatch() {
    let text = "the quick brown fox jumps over the lazy dog while nobody keeps an eye on the kitchen"
    XCTAssertTrue(fuzzyFilter([text], query: "token", text: { $0 }).isEmpty)
    XCTAssertTrue(fuzzyFilter([text + " é"], query: "token", text: { $0 }).isEmpty)
    XCTAssertEqual(fuzzyFilter(["clipboard manager"], query: "clpbrd", text: { $0 }).count, 1)
  }

  func testTextDeepInAHugeClippingIsFound() {
    let filler = String(repeating: "lorem ipsum ", count: 5_000)
    XCTAssertEqual(fuzzyFilter([filler + "needle"], query: "needle", text: { $0 }).count, 1)
    XCTAssertEqual(fuzzyFilter([filler + "é needle"], query: "needle", text: { $0 }).count, 1)
  }

  func testWhitespaceRunsMatchOneSpace() {
    let candidates = ["hello\nworld", "say hello \t world é"]
    XCTAssertEqual(fuzzyFilter(candidates, query: " hello  world ", text: { $0 }), candidates)
  }

  func testCancellationAbortsMidWayThroughSingleLargeItem() {
    let huge = String(repeating: "a", count: 20_000)
    var checks = 0
    let result = fuzzyRank(
      [huge], query: "z",
      shouldStop: {
        checks += 1
        // First check (before item 0) returns false; a subsequent mid-item check cancels.
        return checks > 1
      }, text: { $0 })

    XCTAssertNil(result, "Search must check cancellation inside large items, not only between items")
    XCTAssertGreaterThan(checks, 1)
  }
}
