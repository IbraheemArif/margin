import CoreGraphics
import Foundation
import MarginCore
import PDFKit

/// Reads words from the text of a PDF with PDFKit.
///
/// It stands in for the reader that can also read scans. Pages that are pictures have no words here.
public struct PDFKitReader: PageReading {
  public let canStraighten = true
  private static let mostFound = 2_000
  /// The tests put something here that fails.
  var styled: @Sendable (PDFPage) -> NSAttributedString? = { $0.attributedString }

  public init() {}

  public func isScan(_ page: Page) -> Bool { ScanWords.shared.isScan(page) }

  public func lean(of page: Page) -> Double? { ScanWords.shared.lean(of: page) }

  public func straightened(_ page: Page) async throws -> StraightPage? {
    // Letters that a file has itself lie as they are meant to.
    guard ScanWords.shared.isScan(page) else { return nil }
    _ = try await ScanWords.shared.words(on: page)
    guard let lean = ScanWords.shared.lean(of: page) else { throw NotStraightened.noLines }
    guard abs(lean) > 0.05 * .pi / 180 else { return nil }
    return try await Task.detached(priority: .userInitiated) { try Straightening.straight(page, leaning: lean) }.value
  }
  public func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }

  public func words(on page: Page) async throws -> [PageWord] { try await words(on: page, areStyled: true) }

  public func bareWords(on page: Page) async throws -> [PageWord] { try await words(on: page, areStyled: false) }

  private func words(on page: Page, areStyled: Bool) async throws -> [PageWord] {
    if ScanWords.shared.isScan(page) { return try await ScanWords.shared.words(on: page) }
    guard let (file, index) = page.source else { return [] }
    let place = page.fromFile
    let printed =
      file.withLentPage(index) { lent -> [PageWord]? in
        let content = lent.page
        let text = (content.string ?? "") as NSString
        var words: [PageWord] = []
        var starts: [Int] = []
        var last: CGRect?
        var line = 0
        let ranges = Self.words(in: text)
        var isPlaced = ranges.isEmpty
        for range in ranges {
          guard let box = content.selection(for: range)?.bounds(for: content), !box.isEmpty else {
            continue
          }
          isPlaced = true
          guard page.shows(box.applying(place)) else { continue }
          // Measured before the page is turned, because lines run across it there.
          if let last, box.midY > last.maxY || box.midY < last.minY || box.minX < last.minX {
            line += 1
          }
          last = box
          words.append(PageWord(text.substring(with: range), in: box.applying(place), line: line))
          starts.append(range.location)
        }
        if areStyled {
          var styles = PrintedStyles(lent, read: styled)
          for (index, start) in starts.enumerated() {
            words[index].style = styles.style(at: start, height: words[index].area.height)
          }
        }
        // There are words, and nobody can say where a single one of them stands.
        return isPlaced ? words : nil
      } ?? nil
    guard let printed else { throw PageNotRead() }
    return printed + FieldWords.on(page)
  }

  static func words(in text: NSString) -> [NSRange] {
    var ranges: [NSRange] = []
    var start = 0
    let spaces = CharacterSet.whitespacesAndNewlines
    while start < text.length {
      let space = text.rangeOfCharacter(
        from: spaces, range: NSRange(location: start, length: text.length - start))
      let end = space.location == NSNotFound ? text.length : space.location
      if end > start { ranges.append(NSRange(location: start, length: end - start)) }
      start = end + max(space.length, 1)
    }
    return ranges
  }

  public func search(for text: String, in pages: [Page]) async throws -> FoundWords {
    var found = FoundWords()
    guard let search = WordSearch(text) else { return found }
    for page in pages {
      try Task.checkCancellation()
      // One more than is kept, to know whether there is more.
      let left = Self.mostFound + 1 - found.places.count
      if ScanWords.shared.isScan(page) {
        // Reading takes a while, so the caller decides when that is done.
        if let words = ScanWords.shared.known(page) {
          found.scans.append(page.id)
          found.places += words.places(on: page.id) { search.places(in: $0, atMost: left) }
        } else {
          found.unread.append(page.id)
        }
        continue
      }
      let places = page.source.flatMap { file, index in
        file.withPage(index) { content -> [FoundPlace]? in
          let text = content.string ?? ""
          guard text.contains(where: { !$0.isWhitespace }) else { return nil }
          return search.places(in: text, atMost: left).compactMap { range in
            guard let selection = content.selection(for: range),
              page.shows(selection.bounds(for: content).applying(page.fromFile))
            else { return nil }
            var place = FoundPlace(
              page: page.id,
              areas: selection.selectionsByLine().map {
                $0.bounds(for: content).applying(page.fromFile)
              }, text: (text as NSString).substring(with: range))
            (place.before, place.after) = Self.around(range, in: text as NSString)
            return place
          }
        } ?? nil
      }
      let inFields = FieldWords.on(page).places(on: page.id) {
        search.places(in: $0, atMost: max(left - (places?.count ?? 0), 0))
      }
      if places != nil || !inFields.isEmpty {
        found.places += (places ?? []) + inFields
      } else {
        found.unread.append(page.id)
      }
    }
    if found.places.count > Self.mostFound {
      found.places.removeLast(found.places.count - Self.mostFound)
      found.hasMore = true
    }
    return found
  }

  public func places(sameAs text: String, in pages: [Page]) async throws -> [FoundPlace] {
    let wanted = Self.plain(text)
    // Shorter things are found everywhere and mean nothing.
    guard wanted.count >= 4 else { return [] }
    var found: [FoundPlace] = []
    for page in pages {
      try Task.checkCancellation()
      if ScanWords.shared.isScan(page) {
        let words = (try? await ScanWords.shared.words(on: page)) ?? []
        try Task.checkCancellation()
        found += words.places(on: page.id) { Self.ranges(of: wanted, in: $0) }
      }
      let here = page.source.flatMap { file, index in
        file.withPage(index) { content -> [FoundPlace] in
          let text = content.string ?? ""
          return Self.ranges(of: wanted, in: text).compactMap { range in
            guard let selection = content.selection(for: range),
              page.shows(selection.bounds(for: content).applying(page.fromFile))
            else { return nil }
            let areas = selection.selectionsByLine().map { $0.bounds(for: content).applying(page.fromFile) }
            return FoundPlace(page: page.id, areas: areas, text: (text as NSString).substring(with: range))
          }
        }
      }
      found += here ?? []
      found += FieldWords.on(page).places(on: page.id) { Self.ranges(of: wanted, in: $0) }
      // What was written here is on the page as well. It is measured by its letters: a blank is wider than its answer,
      // and black over the answer would look as if some of it could still be read.
      for (mark, typed) in page.typed {
        found += typed.map { PageWord($0.text, in: $0.area, line: 0) }.places(on: page.id) {
          Self.ranges(of: wanted, in: $0)
        }.map { place in
          var place = place
          place.mark = mark
          return place
        }
      }
    }
    return found
  }

  /// Where a text says something, as whole words and however it is spaced: `555-0104` and `555 0104` are the same, and
  /// *Address* is also in *Address/Adresse*, but not in *addressed*.
  static func ranges(of wanted: String, in text: String) -> [NSRange] {
    var letters: [(plain: Character, start: Int, end: Int, begins: Bool)] = []
    var place = 0
    var isInWord = false
    for character in text {
      let length = character.utf16.count
      let plain = Self.plain(String(character))
      for (index, letter) in plain.enumerated() {
        letters.append((letter, place, place + length, !isInWord && index == 0))
      }
      isInWord = !plain.isEmpty
      place += length
    }
    let wanted = Array(wanted)
    guard !wanted.isEmpty, letters.count >= wanted.count else { return [] }
    var found: [NSRange] = []
    var start = 0
    while start + wanted.count <= letters.count {
      let end = start + wanted.count
      if letters[start].begins, end == letters.count || letters[end].begins,
        (0..<wanted.count).allSatisfy({ letters[start + $0].plain == wanted[$0] }),
        // Over a gap this wide it isn't one thing any more.
        zip(letters[start..<end], letters[(start + 1)..<max(end, start + 1)]).allSatisfy({ $1.start - $0.end <= 3 })
      {
        found.append(NSRange(location: letters[start].start, length: letters[end - 1].end - letters[start].start))
        start = end
      } else {
        start += 1
      }
    }
    return found
  }

  /// Up to a few words on both sides, in one line.
  private static func around(_ range: NSRange, in text: NSString) -> (String, String) {
    func inOneLine(_ part: NSRange) -> String {
      text.substring(with: text.rangeOfComposedCharacterSequences(for: part))
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    let start = max(range.location - 36, 0)
    let end = min(range.upperBound + 60, text.length)
    var before = inOneLine(NSRange(location: start, length: range.location - start))
    // Half a word at the beginning says nothing.
    if start > 0, let space = before.firstIndex(of: " ") { before = "…" + before[before.index(after: space)...] }
    return (before, inOneLine(NSRange(location: range.upperBound, length: end - range.upperBound)))
  }

  private static func plain(_ text: String) -> String {
    text.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil
    )
    .filter { $0.isLetter || $0.isNumber }
  }

  /// Making one takes far longer than asking it.
  private static let kinds = try? NSDataDetector(
    types: NSTextCheckingResult.CheckingType.date.rawValue
      | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
      | NSTextCheckingResult.CheckingType.link.rawValue)

  public func name(for text: String) -> String {
    let finder = Self.kinds
    let range = NSRange(text.startIndex..., in: text)
    // A number often has its name before it, as in *Passport 5550104728*.
    let before = text.prefix { !$0.isNumber }.split(whereSeparator: \.isWhitespace)
    if text.filter(\.isNumber).count >= 6, !text.contains("@"), (1...3).contains(before.count),
      finder?.firstMatch(in: text, range: range)?.resultType != .date
    {
      return before.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
    }
    // Digits in a row can be anything.
    if text.allSatisfy(\.isNumber) { return "Number" }
    let kinds = finder?.matches(in: text, range: range).map { match in
      switch match.resultType {
      case .date: "date"
      // Longer ones are the numbers of accounts and cards.
      case .phoneNumber: text.filter(\.isNumber).count <= 11 || text.contains("+") ? "phone number" : "number"
      default: match.url?.scheme == "mailto" ? "email address" : "web address"
      }
    }
    let name =
      kinds?.first
      ?? (text.filter(\.isNumber).count >= 4 && !text.contains(where: \.isLetter)
        ? "number" : "words")
    return name.prefix(1).uppercased() + name.dropFirst()
  }
}

extension Array where Element == PageWord {
  /// One area for each line the words stand on, from the first word there to the last.
  public var areasByLine: [CGRect] {
    var areas: [CGRect] = []
    var line: Int?
    for word in self {
      if word.line == line, let last = areas.popLast() {
        areas.append(last.union(word.area))
      } else {
        areas.append(word.area)
        line = word.line
      }
    }
    return areas
  }
}
