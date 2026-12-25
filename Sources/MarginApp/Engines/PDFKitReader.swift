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

  public func ink(of words: [PageWord], on page: Page) async -> [CGRect?] {
    let unknown = words.map { _ in CGRect?.none }
    guard !ScanWords.shared.isScan(page), let (file, index) = page.source else { return unknown }
    let place = page.fromFile
    return file.withLentPage(index) { lent in
      let content = lent.page
      let text = (content.string ?? "") as NSString
      let ranges = Self.words(in: text)
      return words.map { word in
        let range = ranges.first { range in
          text.substring(with: range) == word.text
            && content.selection(for: range)?.bounds(for: content).applying(place).isAbout(word.area) == true
        }
        return range.flatMap { Self.ink(of: $0, in: text, on: content) }?.applying(place)
      }
    } ?? unknown
  }

  /// All letters and digits of a word, as they are drawn. Nil if one of them can't be found, because whoever covers only
  /// the others would leave it in sight.
  private static func ink(of range: NSRange, in text: NSString, on page: PDFPage) -> CGRect? {
    // PDFKit counts what is drawn by itself, without the ends of lines.
    var skipped = (0..<range.location).count { [10, 13].contains(text.character(at: $0)) }
    var ink = CGRect.null
    for letter in range.location..<range.upperBound {
      guard let sign = Unicode.Scalar(text.character(at: letter)), CharacterSet.alphanumerics.contains(sign) else {
        continue
      }
      guard let box = page.selection(for: NSRange(location: letter, length: 1))?.bounds(for: page) else { return nil }
      let step = [0, 1, -1, 2, -2, 3, -3].first { step in
        let drawn = page.characterBounds(at: letter - skipped - step)
        return drawn.width > 0.3 && drawn.height > 0.3 && box.minY < drawn.midY && drawn.midY < box.maxY
          && abs(drawn.midX - box.midX) < max(box.width * 0.2, 0.8)
      }
      guard let step else { return nil }
      skipped += step
      ink = ink.union(page.characterBounds(at: letter - skipped))
    }
    return ink.isNull ? nil : ink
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

  /// It measures only the words that say it. A name on every page of a long document would take ten times as long
  /// otherwise.
  public func places(of hidden: Hidden, on page: Page) async throws -> [MarginCore.LastLook.Place] {
    if !ScanWords.shared.isScan(page), let (file, index) = page.source {
      let place = page.fromFile
      let printed =
        file.withLentPage(index) { lent -> [MarginCore.LastLook.Place]? in
          let text = (lent.page.string ?? "") as NSString
          let ranges = Self.words(in: text)
          func area(_ index: Int) -> CGRect? {
            lent.page.selection(for: ranges[index]).map { $0.bounds(for: lent.page) }.flatMap { box in
              box.isEmpty || !page.shows(box.applying(place)) ? nil : box.applying(place)
            }
          }
          // If there are words and none of them has a place, it is no page that could be read.
          guard ranges.isEmpty || ranges.indices.contains(where: { area($0) != nil }) else { return nil }
          return hidden.places(on: page.id, among: ranges.map(text.substring(with:)), area: area)
        } ?? nil
      if let printed {
        let fields = FieldWords.on(page).map { FoundWord($0.text, in: $0.area) }
        return printed + hidden.places(on: page.id, among: fields)
      }
    }
    // Scans, and a page where such a word is partly cropped off: word by word.
    return hidden.places(on: page.id, among: try await bareWords(on: page).map { FoundWord($0.text, in: $0.area) })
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

extension CGRect {
  fileprivate func isAbout(_ other: CGRect) -> Bool {
    abs(minX - other.minX) < 0.5 && abs(minY - other.minY) < 0.5 && abs(width - other.width) < 0.5
      && abs(height - other.height) < 0.5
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
