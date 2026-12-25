import CoreGraphics
import Foundation
import MarginCore
import PDFKit
import Testing

@testable import MarginApp

/// One of the invented papers in `Tests/Papers`, or of others that are made like them, with its right answers and where each letter of them stands.
struct TestPaper: Sendable {
  /// The answers as they are written beside the paper. What each list means is in the README there.
  struct Answers: Decodable, Sendable {
    struct Place: Decodable, Hashable {
      /// Counted from 1.
      var page: Int
      var text: String
      var lines: [String]?
      var sharedWith: [String]?
      var firstNameAlone: Bool?
    }
    struct Detail: Decodable {
      var kind: String
      /// Dates and amounts are only counted.
      var detail: String?
      var places: [Place]?
    }
    struct Trap: Decodable {
      var text: String
      var why: String
      /// The only kind that it is wrong as. As any other nobody minds.
      var `as`: String?
    }

    var mustFind: [Detail]
    var foundButOff: [Detail]
    var mustNotFind: [Trap]
    var unclear: [Detail]
    /// How the picture was made, if it is one.
    var scan: String?
  }

  /// Something that has to be found, at one place.
  struct Place: Sendable {
    var kind: String
    var detail: String
    var page: Int
    var text: String
    var isFirstNameAlone: Bool
  }

  /// What the answers say about a letter.
  enum Say: Equatable, Sendable {
    case nothing
    /// By its number in `places`.
    case mustFind(Int)
    case unclear
    case off(String)
    case trap(String, why: String)
  }

  struct Letter: Sendable {
    let character: Character
    /// The number of its word on the page.
    let word: Int
    /// If all of these are black it can't be read. They lie on the letter itself. The box of its line is no measure for
    /// that: beside a large heading small print has a box that reaches into the next line.
    let points: [CGPoint]
    var says = Say.nothing
    /// What it must not be found as, by the kinds of the answers, also where the answers are unclear otherwise.
    var wrongAs: [String: String] = [:]

    var counts: Bool { character.isLetter || character.isNumber }
  }

  static let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Papers")

  static func names(in folder: URL, areScans: Bool) throws -> [String] {
    try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
      .map { $0.deletingPathExtension().lastPathComponent }
      .filter { $0.hasSuffix("-scan") == areScans }.sorted()
  }

  let name: String
  let detailCount: Int
  private(set) var places: [Place] = []
  /// Page by page, in the order of the text.
  private(set) var letters: [[Letter]]
  /// What the answers name and the paper doesn't have. Then one of them is wrong.
  private(set) var lost: [String] = []

  let pdf: URL

  init(_ name: String, in folder: URL = folder) throws {
    self.name = name
    pdf = folder.appending(path: "\(name).pdf")
    let answers = try JSONDecoder().decode(
      Answers.self, from: Data(contentsOf: folder.appending(path: "\(name).json")))
    detailCount = answers.mustFind.count
    // Where something stands on a scan is known from the paper it is a picture of, and not from reading it.
    let picture = answers.scan?.firstMatch(of: /picture of (.+)\.pdf, turned by ([\d.]+) degrees/)
    let source = picture.map { String($0.1) } ?? name
    let turn = picture.flatMap { Double($0.2) } ?? 0
    try #require(answers.scan == nil || picture != nil, "\(name) doesn't say what it is a picture of")
    let file = try #require(PDFDocument(url: folder.appending(path: "\(source).pdf")))
    letters = (0..<file.pageCount).map { index in
      // One page to the left and the next to the right.
      file.page(at: index).map { Self.letters(of: $0, turnedBy: index.isMultiple(of: 2) ? turn : -turn) } ?? []
    }
    mark(answers)
  }

  private static func letters(of page: PDFPage, turnedBy degrees: Double) -> [Letter] {
    let text = page.string ?? ""
    let whole = page.bounds(for: .mediaBox)
    let turn = CGAffineTransform(translationX: whole.midX, y: whole.midY).rotated(by: degrees * .pi / 180)
      .translatedBy(x: -whole.midX, y: -whole.midY)
    var letters: [Letter] = []
    var (word, place) = (0, 0)
    // PDFKit counts the drawn letters by themselves: without the ends of lines, and some others.
    var skipped = 0
    for character in text {
      let length = character.utf16.count
      defer { place += length }
      if character.isWhitespace {
        word += 1
        if character.isNewline { skipped += 1 }
        continue
      }
      var box = page.selection(for: NSRange(location: place, length: length))?.bounds(for: page) ?? .null
      for next in [0, 1, -1, 2, -2, 3, -3] where character.isLetter || character.isNumber {
        let drawn = page.characterBounds(at: place - skipped - next)
        // It has to stand where its line says, or it is the one beside it. Letters like handwriting lean out of their
        // boxes, and there the box is good enough.
        guard drawn.width > 0.3, drawn.height > 0.3, box.minY < drawn.midY, drawn.midY < box.maxY,
          abs(drawn.midX - box.midX) < max(box.width * 0.2, 0.8)
        else { continue }
        box = drawn
        skipped += next
        break
      }
      let points =
        box.isNull
        ? []
        : [0.3, 0.5, 0.7].flatMap { up in
          [0.25, 0.5, 0.75].map { along in
            CGPoint(x: box.minX + box.width * along, y: box.minY + box.height * up).applying(turn)
          }
        }
      // Some fonts write fi as one letter.
      for plain in String(character).precomposedStringWithCompatibilityMapping {
        letters.append(Letter(character: plain, word: word, points: points))
      }
    }
    return letters
  }

  // MARK: Finding the answers on the pages

  /// The longest first, so that a shop called *KIM LEE NAILS* isn't taken for *KIM LEE*.
  private mutating func mark(_ answers: Answers) {
    var parts: [(place: Answers.Place, says: Say)] = []
    // One that two people share is written down for both, and stands there once.
    var shared: [Answers.Place: Set<String>] = [:]
    for detail in answers.mustFind {
      let name = detail.detail ?? ""
      for place in detail.places ?? [] {
        var plain = place
        plain.sharedWith = nil
        if let others = place.sharedWith {
          if shared[plain]?.contains(name) == true { continue }
          shared[plain, default: []].formUnion(others)
        }
        parts.append((place, .mustFind(places.count)))
        places.append(
          Place(
            kind: detail.kind, detail: name, page: place.page, text: place.text,
            isFirstNameAlone: place.firstNameAlone ?? false))
      }
    }
    for detail in answers.unclear { parts += (detail.places ?? []).map { ($0, .unclear) } }
    for detail in answers.foundButOff {
      parts += (detail.places ?? []).map { ($0, .off("\(detail.kind) \(detail.detail ?? "")")) }
    }
    // These don't say how often they are there.
    var anywhere = answers.mustNotFind.map { trap in
      (text: trap.text, says: trap.as == nil ? Say.trap(trap.text, why: trap.why) : .unclear)
    }
    for detail in answers.foundButOff where detail.places == nil {
      if let text = detail.detail { anywhere.append((text, .off("\(detail.kind) \(text)"))) }
    }
    let written = Set(parts.map { Self.squeezed($0.place.text) })
    // One with a private word in it goes in its turn, and the others only where nothing else is.
    let around = anywhere.filter { item in
      let text = Self.squeezed(item.text)
      return written.contains { text.firstRange(of: $0) != nil }
    }
    let all: [(count: Int, take: (inout TestPaper) -> Void)] =
      parts.map { part in (Self.squeezed(part.place.text).count, { $0.take(part.place, part.says) }) }
      + around.map { item in (Self.squeezed(item.text).count, { $0.takeAll(item.text, item.says) }) }
    // Sorting keeps no order among those of one length.
    for item in all.enumerated().sorted(by: { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }) {
      item.element.take(&self)
    }
    for item in anywhere.sorted(by: { $0.text.count > $1.text.count }) {
      takeAll(item.text, item.says)
      if !letters.indices.contains(where: { !ranges(of: item.text, on: $0, free: false).isEmpty }) {
        lost.append(item.text)
      }
    }
    markWrongKinds(answers.mustNotFind)
  }

  private mutating func take(_ place: Answers.Place, _ says: Say) {
    let page = place.page - 1
    guard letters.indices.contains(page) else { return lost.append("\(place.text) on page \(place.page)") }
    if let whole = ranges(of: place.text, on: page).first { return say(says, of: whole, on: page) }
    // In a narrow column its lines have the other columns between them. The next line is the one closest below.
    var last: CGPoint?
    for line in place.lines ?? [place.text] {
      let ranges = ranges(of: line, on: page)
      func distance(_ range: Range<Int>) -> CGFloat {
        guard let last, let here = letters[page][range.lowerBound].points.first else { return 0 }
        return abs(here.x - last.x) / 4 + (here.y < last.y ? last.y - here.y : 1_000)
      }
      guard let range = ranges.min(by: { distance($0) < distance($1) }) else {
        lost.append("\(line) on page \(place.page)")
        continue
      }
      last = letters[page][range.lowerBound].points.first
      say(says, of: range, on: page)
    }
  }

  private mutating func takeAll(_ text: String, _ says: Say) {
    for page in letters.indices { for range in ranges(of: text, on: page) { say(says, of: range, on: page) } }
  }

  /// These hold over what is unclear as well, such as the street of an office. What is private there stays private.
  private mutating func markWrongKinds(_ traps: [Answers.Trap]) {
    for trap in traps {
      guard let kind = trap.as else { continue }
      for page in letters.indices {
        for index in ranges(of: trap.text, on: page, free: false).joined() {
          if case .mustFind = letters[page][index].says { continue }
          letters[page][index].wrongAs[kind] = "“\(trap.text)” is \(trap.why)"
        }
      }
    }
  }

  private mutating func say(_ says: Say, of range: Range<Int>, on page: Int) {
    for index in range { letters[page][index].says = says }
  }

  /// Where a text stands, however its spaces are. Whole words are asked for first, and only if there are none the parts
  /// of others.
  /// - Parameter free: Only where the answers say nothing yet.
  private func ranges(of text: String, on page: Int, free: Bool = true) -> [Range<Int>] {
    let (looked, all) = (Self.squeezed(text), letters[page])
    guard !looked.isEmpty, all.count >= looked.count else { return [] }
    let found = (0...(all.count - looked.count)).filter { start in
      looked.indices.allSatisfy { index in
        let letter = all[start + index]
        return Self.plain(letter.character) == looked[index] && (!free || letter.says == .nothing)
      }
    }.map { $0..<($0 + looked.count) }
    func isJoined(_ first: Int, _ second: Int) -> Bool {
      all.indices.contains(first) && all.indices.contains(second) && all[first].word == all[second].word
        && all[first].counts && all[second].counts
    }
    let whole = found.filter {
      !isJoined($0.lowerBound - 1, $0.lowerBound) && !isJoined($0.upperBound - 1, $0.upperBound)
    }
    return whole.isEmpty ? found : whole
  }

  private static func squeezed(_ text: String) -> [Character] {
    text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }.map(plain)
  }

  private static func plain(_ character: Character) -> Character {
    switch character {
    case "’": "'"
    case "\u{2010}", "\u{2011}", "\u{ad}": "-"
    default: character
    }
  }
}
