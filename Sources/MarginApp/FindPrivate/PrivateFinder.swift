import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import NaturalLanguage
import os

/// Finds what is private in a document: numbers, names, addresses and so on. All of it is done on this Mac.
///
/// First every page is looked at by itself, and whatever may be private is written down with its reasons (`PageReasons`).
/// Then all of that is judged together (`Judgement`), so that a number is of one kind and a person is one detail. What was
/// found is looked for on every page, however it is written there (`SoughtDetails`).
///
/// It is a guess, and somebody looks at it before anything is covered. In doubt it finds too much rather than too little.
struct PrivateFinder: Sendable {
  /// Something that is known to be of a kind, because it was saved as that.
  struct Known: Sendable {
    var kind: PrivateKind
    var text: String
  }

  /// Something that was typed on a page.
  struct Typed: Sendable {
    var page: Page.ID
    var mark: Mark.ID
    var text: String
    var area: CGRect
    /// What the blank asked for, if it is one of these.
    var kind: PrivateKind?
    /// What the blank is called, if it was written in one.
    var asked: String?
    /// It lies across the page, and nobody covers all of that because of a name in it.
    var isWatermark = false
  }

  /// What is kept of a page until all others were looked at.
  private struct Seen: Sendable {
    var words: KeptWords?
    var sightings: [Sighting] = []
    var plain: [PageReasons.Plain] = []
    var isAboutMoney = false
    /// How many of each kind there are, as far as that can be said before the other pages are read.
    var soFar: [PrivateKind: Int] = [:]
  }

  /// - Parameters:
  ///   - onPart: Called a few times a second with the part that is done, from 0 to 1, how many pages were read, and how many
  ///     of each kind there are by then. Nothing is counted in the first half of a second, which is all that a short document takes.
  ///   - onUnread: Called for each page that couldn't be read.
  static func details(
    in pages: [Page], typed: [Typed] = [], known: [Known] = [], with reader: any PageReading,
    onPart: @Sendable (Double, _ pages: Int, [PrivateKind: Int]?) -> Void = { _, _, _ in },
    onUnread: @Sendable (Page.ID) -> Void = { _ in }
  ) async throws -> [PrivateDetail] {
    // The part of the time that reading takes. Then every page is looked through once more for what the others have.
    let reading = 0.8
    var seen: [Seen] = []
    let begun = ContinuousClock.now
    var saidAt = begun
    var soFar: [PrivateKind: Int] = [:]
    func say(_ part: Double) {
      guard saidAt.duration(to: .now) > .milliseconds(120) else { return }
      saidAt = .now
      onPart(part, seen.count, begun.duration(to: .now) > .milliseconds(500) ? soFar : nil)
    }
    let typedOn = Dictionary(grouping: typed, by: \.page)
    try await HelpedWork.each(of: pages.count) { index in
      let page = pages[index]
      let words: [PageWord]?
      do { words = try await reader.bareWords(on: page) } catch {
        // Nobody reads on for somebody who has gone.
        try Task.checkCancellation()
        words = nil
      }
      return try look(at: words, of: page, number: index, typed: typedOn[page.id] ?? [])
    } take: { index, page in
      seen.append(page)
      if page.words == nil { onUnread(pages[index].id) }
      soFar.merge(page.soFar) { $0 + $1 }
      say(Double(index + 1) / Double(pages.count) * reading)
    }
    try Task.checkCancellation()
    var sightings = seen.flatMap(\.sightings)
    for one in known + typed.compactMap({ item in item.kind.map { Known(kind: $0, text: item.text) } }) {
      if let sighting = sighting(of: one) { sightings.append(sighting) }
    }
    let judgement = Judgement(sightings) {
      OldWords.words.hasCommon($0) || LabelWords.certain.contains($0) || LabelWords.either.contains($0)
    }
    let search = EverywhereSearch(judgement.verdicts, sightings, isAboutMoney: seen.contains(where: \.isAboutMoney))
    var places: [[(detail: Int, place: FoundPlace)]] = []
    var plain: [PrivateKind: [FoundPlace]] = [:]
    let all = seen
    try await HelpedWork.each(of: pages.count) { index in
      try Task.checkCancellation()
      return await search.places(
        on: pages[index], number: index, all[index].words, typed: typedOn[pages[index].id] ?? [],
        plain: all[index].plain, with: reader)
    } take: { index, found in
      places.append(found.details)
      for (kind, place) in found.plain { plain[kind, default: []].append(place) }
      say(reading + Double(index + 1) / Double(pages.count) * (1 - reading))
    }
    try Task.checkCancellation()
    return details(judgement.verdicts, places, plain)
  }

  private static func details(
    _ verdicts: [Judgement.Verdict], _ places: [[(detail: Int, place: FoundPlace)]],
    _ plain: [PrivateKind: [FoundPlace]]
  ) -> [PrivateDetail] {
    var found: [Int: [FoundPlace]] = [:]
    for (detail, place) in places.joined() { found[detail, default: []].append(place) }
    let details = verdicts.enumerated().compactMap { index, verdict in
      found[index].map {
        PrivateDetail(
          kind: verdict.kind, text: verdict.text, label: verdict.label, places: $0, beginsOn: verdict.beginsOn,
          reasons: verdict.reasons)
      }
    }
    // The same date or amount is one, wherever it stands.
    let others = plain.sorted { $0.key.rawValue < $1.key.rawValue }.flatMap { kind, places -> [PrivateDetail] in
      var order: [String] = []
      var byText: [String: [FoundPlace]] = [:]
      for place in places {
        if byText[place.text] == nil { order.append(place.text) }
        byText[place.text, default: []].append(place)
      }
      return order.map { PrivateDetail(kind: kind, text: $0, places: byText[$0] ?? [], beginsOn: false) }
    }
    return details + others
  }

  // MARK: One page

  private static func look(at words: [PageWord]?, of page: Page, number: Int, typed: [Typed]) throws -> Seen {
    let kept = words.map(KeptWords.init)
    let text = PageText(kept?.words ?? [], typed: typed.map { $0.onPage(kept?.up ?? .identity) })
    let page = try PageReasons(text, number: number, height: kept?.height ?? 0)
    var seen = Seen(words: kept, sightings: page.sightings, plain: page.plain, isAboutMoney: page.isAboutMoney)
    for sighting in page.sightings {
      if let kind = Judgement.kind(for: sighting.reasons) { seen.soFar[kind, default: 0] += 1 }
    }
    for plain in page.plain where !plain.isBare { seen.soFar[plain.kind, default: 0] += 1 }
    return seen
  }

  /// What somebody saved about themselves, or typed where it was asked for.
  private static func sighting(of known: Known) -> Sighting? {
    let words = known.text.split(whereSeparator: \.isWhitespace).map(String.init)
    guard known.text.count > 2, !words.isEmpty else { return nil }
    let subject: Sighting.Subject =
      switch known.kind {
      case .name:
        .person(
          words.count > 1
            ? PersonName(given: Array(words.dropLast()), family: [words[words.count - 1]]) : PersonName(words))
      case .tax, .number, .phone: .number(known.text.uppercased().filter { $0.isLetter || $0.isNumber })
      case .address: .address(["saved " + Token.small(known.text)], parts: [])
      default: .words(known.kind, known.text)
      }
    return Sighting(
      subject: subject, text: known.text, page: -1, tokens: 0..<0,
      reasons: [Reason(.saved, known.kind, .certain, page: 0)])
  }
}

extension PrivateFinder.Typed {
  /// - Parameter up: Lays the page upright.
  func onPage(_ up: CGAffineTransform) -> PageText.Typed {
    PageText.Typed(mark: mark, text: text, area: area.applying(up), asked: asked)
  }
}

/// The words of a page, small enough to keep those of thousands of pages until the last one was read.
struct KeptWords: Sendable {
  private let text: String
  private let areas: [SIMD4<Float>]
  /// How far the letters of each word reach. Nothing in it is a number where nobody knows that, as on a scan.
  private let letters: [SIMD4<Float>]
  /// The few words that have letters of several sizes.
  private let sizes: [Int: [WordPart]]
  private let lines: [Int32]
  /// On a page that lies on its side lines run up or down. It is looked through as if it stood upright.
  let up: CGAffineTransform
  /// Up to where words reach on the upright page.
  let height: CGFloat

  init(_ words: [PageWord]) {
    up = words.upright
    let words = up.isIdentity ? words : words.applying(up)
    func small(_ area: CGRect) -> SIMD4<Float> {
      SIMD4(Float(area.minX), Float(area.minY), Float(area.width), Float(area.height))
    }
    text = words.map(\.text).joined(separator: "\n")
    areas = words.map { small($0.area) }
    letters = words.map { $0.letters.map(small) ?? SIMD4(repeating: .nan) }
    sizes = Dictionary(uniqueKeysWithValues: words.enumerated().filter { !$1.sizes.isEmpty }.map { ($0, $1.sizes) })
    lines = words.map { Int32(truncatingIfNeeded: $0.line) }
    height = CGFloat(areas.map { $0.y + $0.w }.max() ?? 0)
  }

  var words: [PageWord] {
    func area(_ small: SIMD4<Float>) -> CGRect {
      CGRect(x: CGFloat(small.x), y: CGFloat(small.y), width: CGFloat(small.z), height: CGFloat(small.w))
    }
    return text.split(separator: "\n", omittingEmptySubsequences: false).prefix(areas.count).enumerated().map {
      index, text in
      var word = PageWord(String(text), in: area(areas[index]), line: Int(lines[index]))
      word.letters = letters[index].x.isNaN ? nil : area(letters[index])
      word.sizes = sizes[index] ?? []
      return word
    }
  }
}
