//
//  FuzzySearch.swift
//  Phulcopy
//
//  Subsequence-based fuzzy matching + ranking shared by the Clipboard and
//  Favorites tabs. Pure Foundation — no third-party deps.
//
//  Performance: the query is normalized once per `fuzzyFilter` call (not once
//  per candidate), and each candidate lowercases its text a single time rather
//  than per character. Cost still grows with total text length (about 0.5 s for
//  25 MB), so clipboard search runs off the main thread.
//

import Foundation

/// Normalizes a raw query for matching: lowercased, whitespace runs collapsed to
/// single spaces, as `[Character]`. Empty for an empty/whitespace query (caller
/// treats that as "match everything").
nonisolated fileprivate func normalizedQuery(_ query: String) -> [Character] {
	Array(
		query
			.split(whereSeparator: { $0.isWhitespace })
			.joined(separator: " ")
			.lowercased()
	)
}

nonisolated extension String {
	/// Fast scorer against an already-normalized query (`[Character]`,
	/// lowercased) — avoids re-normalizing the query for every candidate.
	///
	/// Match = case-insensitive subsequence (every query char appears in order).
	/// Scoring (higher = better):
	///   - Exact equality ............ `Int.max`
	///   - Consecutive run .......... +15 × run length (isolated match: +1)
	///   - Leading character ........ +30
	///   - Word boundary ............ +25 (previous char is space/punctuation)
	///   - Case alignment ........... +3 (matched char is uppercase in the text)
	///   - Early first match ........ +max(0, 20 − firstMatchIndex)
	fileprivate func score(against queryChars: [Character]) -> Int? {
		guard !queryChars.isEmpty else { return nil }

		let original = Array(self)
		guard original.count >= queryChars.count else { return nil } // too short

		let lowered = Array(self.lowercased())
		// `lowercased()` is length-preserving for virtually all clipboard text
		// (ASCII/Latin). When it isn't, fall back to per-char lowercasing so
		// matching stays correct (rare; mirrors legacy `count == 1` semantics).
		let aligned = lowered.count == original.count

		if aligned, lowered == queryChars { return Int.max } // exact match

		var qi = 0 // next query char to consume
		var total = 0
		var run = 0
		var lastIndex = -2 // -2 so the first match is never "consecutive"
		var firstIndex = -1

		for ti in 0..<original.count {
			guard qi < queryChars.count else { break }

			// Case-insensitive compare without per-char allocation when aligned.
			let matches: Bool
			if aligned {
				matches = lowered[ti] == queryChars[qi]
			} else {
				let folded = original[ti].lowercased()
				matches = folded.count == 1 && folded.first == queryChars[qi]
			}
			guard matches else { continue }

			if firstIndex < 0 { firstIndex = ti }

			// Consecutive-run bonus vs isolated-match base.
			if ti == lastIndex + 1 {
				run += 1
				total += 15 * run
			} else {
				run = 0
				total += 1
			}

			// Leading-char / word-boundary bonus.
			if ti == 0 {
				total += 30
			} else if original[ti - 1].isWhitespace || original[ti - 1].isPunctuation {
				total += 25
			}

			// Case-alignment bonus (read from the original, not the lowercased copy).
			if original[ti].isUppercase { total += 3 }

			lastIndex = ti
			qi += 1
		}

		guard qi == queryChars.count else { return nil } // not a subsequence
		total += max(0, 20 - firstIndex) // earlier first match wins
		return total
	}
}

/// Ids of the clipboard items matching `query`, best match first, or nil if the
/// task was cancelled. Runs off the main actor.
///
/// Matches an item's full `content` (never the 60-char `displayContent`, which
/// would silently miss long clippings).
@concurrent nonisolated func fuzzyMatchIds(_ items: [ClipboardItem], query: String) async -> [UUID]? {
	fuzzyRank(items, query: query, shouldStop: { Task.isCancelled }, text: \.content)?.map(\.id)
}

/// Filters and ranks `items` by fuzzy match of the string `text` extracts.
///
/// - Empty/whitespace `query`: returns `items` unchanged, optionally capped to
///   `limit`.
/// - Non-empty `query`: drops non-matches, ranks by score descending, keeps
///   input order on ties, and applies `limit` AFTER filtering so the search
///   sees the entire set.
nonisolated func fuzzyFilter<Element>(
	_ items: [Element],
	query: String,
	limit: Int? = nil,
	text: (Element) -> String
) -> [Element] {
	// Never stops early, so never nil.
	let ranked = fuzzyRank(items, query: query, shouldStop: { false }, text: text) ?? []
	guard let limit else { return ranked }
	return Array(ranked.prefix(limit))
}

/// nil when `shouldStop`, checked before each element, returns true.
nonisolated private func fuzzyRank<Element>(
	_ items: [Element],
	query: String,
	shouldStop: () -> Bool,
	text: (Element) -> String
) -> [Element]? {
	// Normalize once — the hot path scores every candidate against these chars.
	let queryChars = normalizedQuery(query)
	guard !queryChars.isEmpty else { return items }

	var matches: [(score: Int, idx: Int, item: Element)] = []
	for (idx, item) in items.enumerated() {
		if shouldStop() { return nil }
		guard let score = text(item).score(against: queryChars) else { continue }
		matches.append((score, idx, item))
	}

	return matches.sorted {
		if $0.score != $1.score { return $0.score > $1.score } // relevance first
		return $0.idx < $1.idx // input order on tie
	}
	.map(\.item)
}
