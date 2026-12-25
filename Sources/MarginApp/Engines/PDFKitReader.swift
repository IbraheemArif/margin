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

  /// The one way in which the words of a page are cut and measured. Whoever covers some, looks what is under black, or looks
  /// where else the same is written has to get the same ones, or a word could be covered and never be looked for.
  ///
  /// - Parameters:
  ///   - areStyled: Whether they say how they are printed. It makes no other difference.
  ///   - isWanted: Whether anybody wants the words of a page with this text. To measure them takes most of the time.
  private func words(
    on page: Page, areStyled: Bool, if isWanted: (String) -> Bool = { _ in true }
  ) async throws -> [PageWord] {
    if ScanWords.shared.isScan(page) { return try await ScanWords.shared.words(on: page) }
    guard let (file, index) = page.source else { return [] }
    var result = PageRead()
    // Now and then PDFKit can't say how the letters look, only because another thread asks for a font at that moment.
    for _ in 0..<3 where !result.isWhole {
      result =
        file.withLentPage(index) { read(page, lent: $0, areStyled: areStyled, if: isWanted) } ?? PageRead(isWhole: true)
    }
    guard let printed = result.words else { throw PageNotRead() }
    return printed + FieldWords.on(page)
  }

  private struct PageRead {
    /// Nil if there are some, and nobody can say where a single one of them stands.
    var words: [PageWord]?
    /// Whether nothing is missing that was asked for and could be there another time.
    var isWhole = false
  }

  private func read(_ page: Page, lent: LentPage, areStyled: Bool, if isWanted: (String) -> Bool) -> PageRead {
    let (content, place) = (lent.page, page.fromFile)
    let string = content.string ?? ""
    let text = string as NSString
    let ranges = Self.words(in: text)
    func box(_ range: NSRange) -> CGRect? {
      content.selection(for: range).map { $0.bounds(for: content) }.flatMap { $0.isEmpty ? nil : $0 }
    }
    guard isWanted(string) else {
      let isPlaced = ranges.isEmpty || ranges.contains { box($0) != nil }
      return PageRead(words: isPlaced ? [] : nil, isWhole: true)
    }
    var boxes: [(letters: NSRange, box: CGRect, line: Int)] = []
    var last: CGRect?
    var line = 0
    var isPlaced = ranges.isEmpty
    for range in ranges {
      guard let box = box(range) else { continue }
      isPlaced = true
      guard page.shows(box.applying(place)) else { continue }
      // Measured before the page is turned, because lines run across it there.
      if let last, box.midY > last.maxY || box.midY < last.minY || box.minX < last.minX { line += 1 }
      last = box
      boxes.append((range, box, line))
    }
    guard isPlaced else { return PageRead(words: nil, isWhole: true) }
    var letters = LetterShapes(content, saying: text, boxes)
    var words: [PageWord] = []
    var places: [OwnHeights.Word] = []
    for (range, box, line) in boxes {
      var sizes: ClosedRange<CGFloat>?
      words.append(PageWord(text.substring(with: range), in: box.applying(place), line: line))
      words[words.count - 1].letters = letters.reach(of: range, in: box, sizes: &sizes)?.applying(place)
      places.append(OwnHeights.Word(letters: range, box: box, line: line, sizes: sizes))
    }
    // Only the fonts say how high the words on such a line are, and where one of them ends.
    let isUneven = OwnHeights.areUneven(places)
    guard areStyled || isUneven else { return PageRead(words: words, isWhole: true) }
    var styles = PrintedStyles(lent, read: styled)
    if areStyled {
      for (index, word) in places.enumerated() {
        words[index].style = styles.style(at: word.letters.location, height: words[index].area.height)
      }
    }
    if isUneven, case let own = OwnHeights(places, styles.fonts).corrected(letters), !own.isEmpty {
      words = words.enumerated().flatMap { index, word -> [PageWord] in
        guard let parts = own[index] else { return [word] }
        return word.standing(parts, saying: text, on: place) {
          areStyled ? styles.style(at: $0.location, height: $1.height) : nil
        }
      }
    }
    return PageRead(words: words, isWhole: !isUneven || styles.areKnown || styles.areGivenUp)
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

  /// Most pages say nothing of it, and those are not measured.
  public func places(of hidden: Hidden, on page: Page) async throws -> [MarginCore.LastLook.Place] {
    let words = try await words(on: page, areStyled: false) { hidden.mayBeSaid(in: $0) }
    return hidden.places(on: page.id, among: words.map(\.whole))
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

extension PageWord {
  /// The same word as high as its letters. PDFKit takes two words for one if the second is of another size, however far
  /// behind the first one it stands: the end of a name and the beginning of the small print beside it.
  fileprivate func standing(
    _ own: [LetterShapes.Own], saying text: NSString, on page: CGAffineTransform,
    style: (NSRange, CGRect) -> PrintedStyle?
  ) -> [PageWord] {
    let apart = own.reduce(into: [[LetterShapes.Own]]()) { words, next in
      let room = -min(words.last?.last?.size ?? 0, next.size) / 2
      if let last = words.last?.last, last.ink.insetBy(dx: room, dy: room).intersects(next.ink) {
        words[words.count - 1].append(next)
      } else {
        words.append([next])
      }
    }
    return apart.map { parts in
      var word = self
      word.area = parts.reduce(CGRect.null) { $0.union($1.area) }.applying(page)
      let ink = parts.reduce(CGRect.null) { $0.union($1.ink) }.applying(page)
      word.letters = apart.count == 1 ? letters?.union(ink) ?? ink : ink
      if parts.count > 1 {
        word.sizes = parts.map { WordPart(area: $0.area.applying(page), letters: $0.ink.applying(page)) }
      }
      if apart.count > 1 {
        let letters = parts.dropFirst().reduce(parts[0].letters) { NSUnionRange($0, $1.letters) }
        word.text = text.substring(with: letters)
        word.style = style(letters, word.area)
      }
      return word
    }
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
