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
}
