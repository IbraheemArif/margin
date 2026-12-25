import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// Looks through each page for everything that was judged to be private in the document, however it is written there.
struct EverywhereSearch: Sendable {
  private let verdicts: [Judgement.Verdict]
  private let sought: SoughtDetails
  /// Which detail each of the sought words is for.
  private let details: [Int]
  /// The places where a page itself said it, by the page.
  private let seen: [Int: [(detail: Int, tokens: Range<Int>, isSure: Bool)]]
  /// What people are called first who can only be told by the words around: *Rose* and *Mark*, with whose names these are.
  private let everyday: [String: [Int]]
  /// Only in a document about money is a number with two places after the point an amount.
  private let isAboutMoney: Bool

  init(_ verdicts: [Judgement.Verdict], _ sightings: [Sighting], isAboutMoney: Bool) {
    (self.verdicts, self.isAboutMoney) = (verdicts, isAboutMoney)
    let all = verdicts.enumerated().flatMap { index, verdict in verdict.sought.map { (index, $0) } }
    details = all.map(\.0)
    sought = SoughtDetails(all.map(\.1))
    var seen: [Int: [(detail: Int, tokens: Range<Int>, isSure: Bool)]] = [:]
    for (index, verdict) in verdicts.enumerated() {
      for number in verdict.sightings where sightings[number].page >= 0 {
        let sighting = sightings[number]
        let isSure = sighting.reasons.weight(for: verdict.kind) >= [Reason].enough
        seen[sighting.page, default: []].append((index, sighting.tokens, isSure))
      }
    }
    self.seen = seen
    var everyday: [String: [Int]] = [:]
    for (index, verdict) in verdicts.enumerated() {
      for name in verdict.everydayNames { everyday[name, default: []].append(index) }
    }
    self.everyday = everyday
  }

  private struct Claim {
    var detail: Int
    var tokens: Range<Int>
    /// It goes over the other side of *ELLIS/NORA* only because that is the rest of one name, whoever has it.
    var isWidened = false
  }

  /// Everything that is private on one page, in reading order.
  func places(
    on page: Page, number: Int, _ kept: KeptWords?, typed: [PrivateFinder.Typed], plain: [PageReasons.Plain],
    with reader: any PageReading
  ) async -> (details: [(detail: Int, place: FoundPlace)], plain: [(PrivateKind, FoundPlace)]) {
    let text = PageText(kept?.words ?? [], typed: typed.map { $0.onPage(kept?.up ?? .identity) })
    guard !text.tokens.isEmpty else { return ([], []) }
    let up = kept?.up ?? .identity
    var claims = (seen[number] ?? []).map { Claim(detail: $0.detail, tokens: $0.tokens) }
    let inPassages = sought.places(among: text.passages.map { text.tokens[$0].map(\.text) })
    let found = zip(text.passages, inPassages).flatMap { passage, found in
      found.map { one in
        (word: one.word, words: passage.lowerBound + one.words.lowerBound..<passage.lowerBound + one.words.upperBound)
      }
    }
    let words = WordSense(text.tokens)
    if !found.isEmpty || !everyday.isEmpty {
      let names = NamePlaces(text: text, words: words)
      for one in found {
        let detail = details[one.word]
        guard let tokens = verdicts[detail].kind == .name ? names.place(of: one.words) : one.words else { continue }
        claims.append(Claim(detail: detail, tokens: tokens, isWidened: isWidened(one.words, to: tokens, in: text)))
      }
      for (index, token) in text.tokens.enumerated() {
        guard let people = everyday[token.small] else { continue }
        let ticket = names.ticket(ofFamily: index)
        guard ticket != nil || names.isSomebody(index) else { continue }
        claims += people.map { Claim(detail: $0, tokens: ticket ?? index..<index + 1, isWidened: ticket != nil) }
      }
    }
    let others = plain.filter { !$0.isBare || isAboutMoney }
    let (claimed, taken) = wholeRows(apart(claims, in: text, words), in: text, others: others)
    let placer = await PlaceOnPage(text: text, page: page, up: up, covered: claimed.map(\.tokens), with: reader)
    let details = claimed.flatMap { claim in placer.places(claim.tokens).map { (claim.detail, $0) } }
    let left = others.filter { !$0.tokens.contains(where: taken.contains) }
    return (details, left.flatMap { one in placer.places(one.tokens).map { (one.kind, $0) } })
  }

  private func isWidened(_ words: Range<Int>, to all: Range<Int>, in text: PageText) -> Bool {
    all.contains { text.tokens[$0].back == "/" && text.isCut($0 + 1) && words.contains($0) != words.contains($0 + 1) }
  }

  /// Digits that stand in a row are one number, or two of which nobody can say where one ends. So nothing of the row stays
  /// readable once a part of it was found, whatever that was taken for. A date and an amount are neither.
  private func wholeRows(
    _ found: (claims: [Claim], taken: Set<Int>), in text: PageText, others: [PageReasons.Plain]
  ) -> (claims: [Claim], taken: Set<Int>) {
    var (claims, taken) = found
    let isOther = Set(others.flatMap(\.tokens))
    /// Whether a word is more of the row, with the one at `side` between it and the number.
    func goesOn(_ index: Int, joinedAt: Int, after: Int) -> Bool {
      let token = text.tokens[index]
      return !taken.contains(index) && !isOther.contains(index) && token.mark == nil && text.isJoined(joinedAt)
        && !text.tokens[after].isEnd && NumberReasons.isRow(token)
    }
    for index in claims.indices where [.tax, .number, .phone].contains(verdicts[claims[index].detail].kind) {
      var tokens = claims[index].tokens
      guard text.tokens[tokens.lowerBound].mark == nil else { continue }
      let passage = text.passage(of: tokens.lowerBound)
      while tokens.upperBound < passage.upperBound,
        goesOn(tokens.upperBound, joinedAt: tokens.upperBound, after: tokens.upperBound - 1)
      {
        tokens = tokens.lowerBound..<tokens.upperBound + 1
        taken.insert(tokens.upperBound - 1)
      }
      while tokens.lowerBound > passage.lowerBound,
        goesOn(tokens.lowerBound - 1, joinedAt: tokens.lowerBound, after: tokens.lowerBound - 1)
      {
        tokens = tokens.lowerBound - 1..<tokens.upperBound
        taken.insert(tokens.lowerBound)
      }
      claims[index].tokens = tokens
    }
    return (claims, taken)
  }

  /// Whoever stands by themselves in an address, between commas or on a line, keeps their own words, and the address has what
  /// is before and after them. Otherwise a name would stay readable without a word if somebody leaves the address as it is.
  private func withoutNames(_ claims: [Claim], in text: PageText) -> [Claim] {
    let names = claims.filter { claim in
      let (tokens, last) = (claim.tokens, text.tokens[claim.tokens.upperBound - 1])
      return verdicts[claim.detail].kind == .name && tokens.count > 1
        && (text.tokens[tokens.lowerBound].gap != .space || text.tokens[max(tokens.lowerBound - 1, 0)].isEnd)
        && (last.isEnd || tokens.upperBound == text.tokens.count || text.tokens[tokens.upperBound].gap != .space)
    }.map(\.tokens)
    guard !names.isEmpty else { return claims }
    return claims.flatMap { claim -> [Claim] in
      guard verdicts[claim.detail].kind == .address else { return [claim] }
      var (pieces, start): ([Claim], Int) = ([], claim.tokens.lowerBound)
      for name in Set(names).sorted(by: { $0.lowerBound < $1.lowerBound })
      where name.lowerBound >= start && name.upperBound <= claim.tokens.upperBound && name != claim.tokens {
        if name.lowerBound > start { pieces.append(Claim(detail: claim.detail, tokens: start..<name.lowerBound)) }
        start = name.upperBound
      }
      if start < claim.tokens.upperBound {
        pieces.append(Claim(detail: claim.detail, tokens: start..<claim.tokens.upperBound))
      }
      return pieces
    }
  }

  /// Each word is a part of one detail only: the one that is taken, and then the one that goes over more words. Only a
  /// family name stays with everybody who has it.
  private func apart(_ claims: [Claim], in text: PageText, _ words: WordSense) -> (claims: [Claim], taken: Set<Int>) {
    func rank(_ claim: Claim) -> [Int] {
      let verdict = verdicts[claim.detail]
      let kind =
        switch verdict.kind {
        case .email, .tax, .number, .birth, .phone: 0
        case .address, .name: 1
        default: 2
        }
      return [
        verdict.beginsOn ? 0 : 1, kind, claim.isWidened ? 1 : 0, -claim.tokens.count, claim.tokens.lowerBound,
        claim.detail,
      ]
    }
    var (kept, owner): ([Claim], [Int: Int]) = ([], [:])
    for claim in withoutNames(claims, in: text).map({ ($0, rank($0)) }).sorted(by: {
      $0.1.lexicographicallyPrecedes($1.1)
    }).map(\.0) {
      let free = claim.tokens.filter { owner[$0] == nil }
      if free.isEmpty {
        // The same words, for another one of the family.
        guard !claim.isWidened, let index = owner[claim.tokens.lowerBound], kept[index].tokens == claim.tokens,
          kept[index].detail != claim.detail,
          verdicts[claim.detail].kind == .name, verdicts[kept[index].detail].kind == .name,
          !kept.contains(where: { $0.detail == claim.detail && $0.tokens == claim.tokens })
        else { continue }
        kept.append(claim)
        continue
      }
      var tokens = claim.tokens
      if free.count < claim.tokens.count {
        // A part of it that nobody else has, if it is all in one piece.
        guard let first = free.first, let last = free.last, last - first + 1 == free.count else { continue }
        if let index = claim.tokens.compactMap({ owner[$0] }).first, kept[index].detail == claim.detail {
          // Two pieces of one detail that lie on each other are one.
          let whole =
            min(
              kept[index].tokens.lowerBound, claim.tokens.lowerBound)..<max(
              kept[index].tokens.upperBound, claim.tokens.upperBound)
          kept[index].tokens = whole
          for token in whole where owner[token] == nil { owner[token] = index }
          continue
        }
        tokens = first..<last + 1
        // *Miller Yard* without *Miller* says nothing.
        let isAddress = verdicts[claim.detail].kind == .address
        if isAddress, !text.tokens[tokens].contains(where: { $0.hasDigit || words.isUnknown($0) }) { continue }
      }
      for token in tokens { owner[token] = kept.count }
      kept.append(Claim(detail: claim.detail, tokens: tokens))
    }
    return (kept.sorted { ($0.tokens.lowerBound, $0.detail) < ($1.tokens.lowerBound, $1.detail) }, Set(owner.keys))
  }
}
