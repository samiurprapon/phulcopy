/*
 FuzzySearchTests.swift
 Phulcopy

 Ranking/filtering semantics of fuzzyFilter: empty-query passthrough,
 exact-match priority, subsequence rules, tie-breaking, and limit order.
*/

import XCTest
@testable import Phulcopy

@MainActor
final class FuzzySearchTests: XCTestCase {

	private func item(_ content: String) -> ClipboardItem {
		ClipboardItem(content: content, timestamp: Date())
	}

	private func contents(_ result: [ClipboardItem]) -> [String] {
		result.map(\.content)
	}

	// MARK: - Empty query

	func testEmptyOrWhitespaceQueryReturnsItemsUnchangedInOrder() {
		let items = [item("alpha"), item("beta"), item("gamma")]
		XCTAssertEqual(contents(fuzzyFilter(items, query: "")), ["alpha", "beta", "gamma"])
		XCTAssertEqual(contents(fuzzyFilter(items, query: "  \n\t ")), ["alpha", "beta", "gamma"])
	}

	func testEmptyQueryAppliesLimitAsPrefixCap() {
		let items = (1...5).map { item("item\($0)") }
		XCTAssertEqual(contents(fuzzyFilter(items, query: "", limit: 3)), ["item1", "item2", "item3"])
	}

	// MARK: - Matching

	func testExactMatchRankedFirst() {
		let items = [item("say hello"), item("hello")]
		XCTAssertEqual(contents(fuzzyFilter(items, query: "hello")), ["hello", "say hello"])
	}

	func testCaseInsensitiveExactMatchRankedFirst() {
		let items = [item("say hello"), item("HELLO")]
		XCTAssertEqual(contents(fuzzyFilter(items, query: "hello")).first, "HELLO")
	}

	func testNonSubsequenceDropped() {
		XCTAssertTrue(fuzzyFilter([item("hello")], query: "xyz").isEmpty)
	}

	func testSubsequenceCharacterOrderEnforced() {
		XCTAssertEqual(contents(fuzzyFilter([item("hello")], query: "hlo")), ["hello"])
		XCTAssertTrue(fuzzyFilter([item("hello")], query: "oell").isEmpty)
	}

	func testCaseInsensitiveSubsequence() {
		XCTAssertEqual(contents(fuzzyFilter([item("hello")], query: "HLO")), ["hello"])
	}

	func testMatchesFullContentBeyondDisplayTruncation() {
		// "z" sits at index 65 — past displayContent's 60-char cut. Matching
		// must use the full content, not the truncated display string.
		let long = String(repeating: "x", count: 65) + "z"
		XCTAssertEqual(contents(fuzzyFilter([item(long)], query: "xz")), [long])
	}

	// MARK: - Ranking and limit

	func testLimitAppliedAfterFilteringNotBefore() {
		let items = [item("xa"), item("ab"), item("no-match")]
		let result = contents(fuzzyFilter(items, query: "a", limit: 2))
		XCTAssertEqual(result, ["ab", "xa"]) // leading-char match beats interior; non-match absent
	}

	func testEqualScoresPreserveInputOrder() {
		// "xa" and "ya" score identically (interior isolated match) — input
		// order (recency) must break the tie.
		let items = [item("xa"), item("ya")]
		XCTAssertEqual(contents(fuzzyFilter(items, query: "a")), ["xa", "ya"])
	}

	func testWordBoundaryRunBeatsShortConsecutiveRun() {
		// "a-b-c": three word-boundary hits (103) vs "xabc": one short run (65).
		let items = [item("xabc"), item("a-b-c")]
		XCTAssertEqual(contents(fuzzyFilter(items, query: "abc")), ["a-b-c", "xabc"])
	}

	func testQueryWhitespaceRunsCollapsed() {
		let items = [item("a b"), item("ab")]
		// "a  b" normalizes to "a b": matches the spaced string only.
		XCTAssertEqual(contents(fuzzyFilter(items, query: "a  b")), ["a b"])
	}
}
