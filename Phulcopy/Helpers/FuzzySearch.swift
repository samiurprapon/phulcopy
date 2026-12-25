//
//  FuzzySearch.swift
//  Phulcopy
//
//  Fuzzy matching and ranking for the searchable tabs. Cost grows with total
//  text length, so clipboard search runs off the main thread.
//

import Foundation

/// Lowercased, with whitespace runs collapsed to single spaces. Empty means
/// "match everything".
nonisolated private func normalizedQuery(_ query: String) -> [Character] {
  Array(
    query
      .split(whereSeparator: { $0.isWhitespace })
      .joined(separator: " ")
      .lowercased()
  )
}

nonisolated private enum ScoreOutcome {
  case matched(Int)
  case noMatch
  case cancelled
}

// MARK: - Matcher

/// Scores one text in a single pass, one lowercased character at a time. Whitespace runs
/// count as one space, and leading or trailing whitespace is ignored. Higher is better:
///   - The whole text equals the query ... `Int.max`
///   - Contains the query as typed ....... 3, 2 or 1 million: whole word, start of a
///     word, or inside one
///   - Scattered letters, in order ....... below 1 million, and only when they sit within
///     `maxSpan`; otherwise nearly any long text would match a short query. Looked for
///     only in the first `scatteredLimit` characters, to keep huge clippings fast
/// `Unit` is `UInt8` for ASCII text, which is much faster, and `Character` for the rest.
nonisolated private struct Matcher<Unit: Equatable> {
  private struct Path {
    var start = -1
    var last = -1
    var run = 0
    var points = 0
  }

  private static var tierValue: Int { 1_000_000 }
  private static var scatteredLimit: Int { 10_000 }

  private let query: [Unit]
  private let space: Unit
  private let maxSpan: Int
  /// Knuth–Morris–Pratt table: how much of the query still matches after a mismatch.
  private let fallback: [Int]

  private var position = 0
  private var previousIsWord = false
  private var pendingSpace = false

  private var matchedLength = 0
  /// Whether a word can start at each of the last `query.count` positions. `slot` is the
  /// current one, so the next slot is the oldest.
  private var wordStarts: [Bool]
  private var slot = 0
  /// A match whose next character, still unread, decides if it is a whole word.
  private var openMatch: (start: Int, startsWord: Bool)?
  private var bestContained = 0

  /// `paths[k]` is the latest-starting way to match `query[0...k]`.
  private var paths: [Path]
  private var bestScattered = 0

  /// Nothing later in the text can score higher.
  private(set) var isSettled = false

  /// `query` must not be empty.
  init(query: [Unit], space: Unit) {
    self.query = query
    self.space = space
    maxSpan = query.count * 2 + 4
    wordStarts = Array(repeating: false, count: query.count)
    paths = Array(repeating: Path(), count: query.count)

    var fallback = Array(repeating: 0, count: query.count)
    var length = 0
    for i in query.indices.dropFirst() {
      while length > 0, query[i] != query[length] { length = fallback[length - 1] }
      if query[i] == query[length] { length += 1 }
      fallback[i] = length
    }
    self.fallback = fallback
  }

  mutating func addWhitespace() {
    pendingSpace = position > 0
  }

  mutating func add(_ unit: Unit, isWord: Bool, isUppercase: Bool) {
    if pendingSpace {
      pendingSpace = false
      advance(space, isWord: false, isUppercase: false)
    }
    advance(unit, isWord: isWord, isUppercase: isUppercase)
  }

  /// Call once, after the last character. `nil` means no match.
  mutating func finish() -> Int? {
    if let match = openMatch {
      if match.start == 0 && position == query.count { return Int.max }
      closeMatch(match, endsWord: true)
    }
    if bestContained > 0 { return bestContained }
    return bestScattered > 0 ? min(bestScattered, Self.tierValue - 1) : nil
  }

  private mutating func advance(_ unit: Unit, isWord: Bool, isUppercase: Bool) {
    let isBoundary = !(previousIsWord && isWord)
    if let match = openMatch { closeMatch(match, endsWord: isBoundary) }
    slot = slot + 1 == query.count ? 0 : slot + 1
    wordStarts[slot] = isBoundary

    while matchedLength > 0, query[matchedLength] != unit { matchedLength = fallback[matchedLength - 1] }
    if query[matchedLength] == unit { matchedLength += 1 }
    if matchedLength == query.count {
      let oldest = slot + 1 == query.count ? 0 : slot + 1
      openMatch = (position - query.count + 1, wordStarts[oldest])
      matchedLength = fallback[matchedLength - 1]
    }

    // Any contained match outranks every scattered one.
    if position < Self.scatteredLimit, bestContained == 0, openMatch == nil {
      extendPaths(unit, isBoundary: isBoundary, isUppercase: isUppercase)
    }

    position += 1
    previousIsWord = isWord
  }

  private mutating func closeMatch(_ match: (start: Int, startsWord: Bool), endsWord: Bool) {
    openMatch = nil
    let tier = match.startsWord ? (endsWord ? 3 : 2) : 1
    bestContained = max(bestContained, tier * Self.tierValue + earlyBonus(match.start))
    isSettled = tier == 3
  }

  private mutating func extendPaths(_ unit: Unit, isBoundary: Bool, isUppercase: Bool) {
    // Backwards, so one character never fills two places in the query.
    for k in stride(from: query.count - 1, through: 0, by: -1) where query[k] == unit {
      var path = k == 0 ? Path(start: position) : paths[k - 1]
      guard path.start >= 0, position - path.start < maxSpan else { continue }

      if k > 0, path.last == position - 1 {
        path.run += 1
        path.points += 15 * path.run
      } else {
        path.run = 0
        path.points += 1
      }
      if isBoundary { path.points += 25 }
      if isUppercase { path.points += 3 }
      path.last = position
      paths[k] = path

      if k == query.count - 1 {
        bestScattered = max(bestScattered, path.points + earlyBonus(path.start))
      }
    }
  }

  private func earlyBonus(_ start: Int) -> Int { max(0, 20 - start) }
}

// MARK: - Scoring

nonisolated private func isASCIIWhitespace(_ byte: UInt8) -> Bool {
  byte == 32 || (9...13).contains(byte)
}

nonisolated private func lowercasedASCII(_ byte: UInt8) -> UInt8 {
  byte >= 65 && byte <= 90 ? byte + 32 : byte
}

/// `nil` when the text isn't plain ASCII, so it needs the `Character` pass.
nonisolated private func scoreASCII(
  _ bytes: UnsafeBufferPointer<UInt8>, query: [UInt8], shouldStop: () -> Bool
) -> ScoreOutcome? {
  // Most texts don't match, so first check cheaply that the letters occur in order.
  var found = 0
  for i in bytes.indices {
    if i & 0xFFF == 0, shouldStop() { return .cancelled }
    let byte = bytes[i]
    guard byte < 128 else { return nil }
    if (isASCIIWhitespace(byte) ? 32 : lowercasedASCII(byte)) == query[found] {
      found += 1
      if found == query.count { break }
    }
  }
  guard found == query.count else { return .noMatch }

  var matcher = Matcher(query: query, space: 32)
  for i in bytes.indices {
    if i & 0xFFF == 0, shouldStop() { return .cancelled }
    let byte = bytes[i]
    guard byte < 128 else { return nil }
    if isASCIIWhitespace(byte) {
      matcher.addWhitespace()
      continue
    }
    let lower = lowercasedASCII(byte)
    let isWord = (lower >= 97 && lower <= 122) || (byte >= 48 && byte <= 57)
    matcher.add(lower, isWord: isWord, isUppercase: lower != byte)
    if matcher.isSettled { break }
  }
  return matcher.finish().map { .matched($0) } ?? .noMatch
}

nonisolated extension String {
  /// Expects the output of `normalizedQuery`. Checks `shouldStop` periodically for
  /// large clippings.
  fileprivate func score(against query: [Character], shouldStop: () -> Bool) -> ScoreOutcome {
    guard !query.isEmpty, utf8.count >= query.count else { return .noMatch }

    let asciiQuery = query.compactMap(\.asciiValue)
    if asciiQuery.count == query.count {
      let outcome = utf8.withContiguousStorageIfAvailable {
        scoreASCII($0, query: asciiQuery, shouldStop: shouldStop)
      }
      if let outcome, let outcome { return outcome }
    }

    var matcher = Matcher<Character>(query: query, space: " ")
    var offset = 0
    for char in self {
      if offset & 0xFFF == 0, shouldStop() { return .cancelled }
      offset += 1
      if char.isWhitespace {
        matcher.addWhitespace()
        continue
      }
      let folded = char.lowercased()
      matcher.add(
        folded.count == 1 ? folded.first ?? char : char,
        isWord: char.isLetter || char.isNumber,
        isUppercase: char.isUppercase
      )
      if matcher.isSettled { break }
    }
    return matcher.finish().map { .matched($0) } ?? .noMatch
  }
}

// MARK: - Ranking

/// Ids of the matching items, best match first, or `nil` if the task was
/// cancelled. Searches the full `content`, not the shortened `displayContent`.
@concurrent nonisolated func fuzzyMatchIds(_ items: [ClipboardItem], query: String) async -> [UUID]? {
  fuzzyRank(items, query: query, shouldStop: { Task.isCancelled }, text: \.content)?.map(\.id)
}

/// Matching items, best match first; ties and an empty query keep the input
/// order. `limit` applies after filtering, so the search covers every item.
nonisolated func fuzzyFilter<Element>(
  _ items: [Element],
  query: String,
  limit: Int? = nil,
  text: (Element) -> String
) -> [Element] {
  let ranked = fuzzyRank(items, query: query, shouldStop: { false }, text: text) ?? []
  guard let limit else { return ranked }
  return Array(ranked.prefix(limit))
}

/// `nil` when `shouldStop` returns `true` (checked before and during each element).
nonisolated func fuzzyRank<Element>(
  _ items: [Element],
  query: String,
  shouldStop: () -> Bool,
  text: (Element) -> String
) -> [Element]? {
  let queryChars = normalizedQuery(query)
  guard !queryChars.isEmpty else { return items }

  var matches: [(score: Int, idx: Int, item: Element)] = []
  for (idx, item) in items.enumerated() {
    if shouldStop() { return nil }
    switch text(item).score(against: queryChars, shouldStop: shouldStop) {
    case .matched(let score):
      matches.append((score, idx, item))
    case .noMatch:
      continue
    case .cancelled:
      return nil
    }
  }

  return matches.sorted {
    if $0.score != $1.score { return $0.score > $1.score }
    return $0.idx < $1.idx
  }
  .map(\.item)
}
