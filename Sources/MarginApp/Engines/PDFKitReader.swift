import CoreGraphics
import Foundation
import MarginCore
import PDFKit

/// Reads words from the text of a PDF with PDFKit.
///
/// It stands in for the reader that can also read scans. Pages that are pictures have no words here.
public struct PDFKitReader: PageReading {
  public let canStraighten = false
  private static let mostFound = 2_000

  public init() {}

  public func straightened(_ page: Page) async throws -> StraightPage? { nil }
  public func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }

  public func words(on page: Page) async throws -> [PageWord] {
    guard let (file, index) = page.source else { return [] }
    let place = page.fromFile
    return file.withPage(index) { content in
      let text = (content.string ?? "") as NSString
      var words: [PageWord] = []
      var last: CGRect?
      var line = 0
      for range in Self.words(in: text) {
        guard let box = content.selection(for: range)?.bounds(for: content), !box.isEmpty else {
          continue
        }
        // Measured before the page is turned, because lines run across it there.
        if let last, box.midY > last.maxY || box.midY < last.minY || box.minX < last.minX {
          line += 1
        }
        last = box
        words.append(PageWord(text.substring(with: range), in: box.applying(place), line: line))
      }
      return words
    } ?? []
  }

  private static func words(in text: NSString) -> [NSRange] {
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

  public func places(of text: String, in pages: [Page]) async throws -> [FoundPlace] {
    let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !wanted.isEmpty else { return [] }
    var found: [FoundPlace] = []
    for page in pages {
      try Task.checkCancellation()
      guard let (file, index) = page.source, found.count < Self.mostFound else { continue }
      let place = page.fromFile
      found +=
        file.withPage(index) { content in
          let text = (content.string ?? "") as NSString
          var places: [FoundPlace] = []
          var start = 0
          while start < text.length, places.count < Self.mostFound {
            let range = text.range(
              of: wanted, options: [.caseInsensitive, .diacriticInsensitive],
              range: NSRange(location: start, length: text.length - start))
            guard range.location != NSNotFound else { break }
            start = range.location + max(range.length, 1)
            guard let selection = content.selection(for: range) else { continue }
            places.append(
              FoundPlace(
                page: page.id,
                areas: selection.selectionsByLine().map {
                  $0.bounds(for: content).applying(place)
                }, text: text.substring(with: range)))
          }
          return places
        } ?? []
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
      let words = try await words(on: page)
      for start in words.indices {
        var joined = ""
        for end in start..<min(words.count, start + 8) {
          joined += Self.plain(words[end].text)
          if joined == wanted {
            let part = Array(words[start...end])
            found.append(
              FoundPlace(
                page: page.id, areas: part.areasByLine,
                text: part.map(\.text).joined(separator: " ")))
            break
          }
          if !wanted.hasPrefix(joined) || joined.isEmpty { break }
        }
      }
    }
    return found
  }

  private static func plain(_ text: String) -> String {
    text.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil
    )
    .filter { $0.isLetter || $0.isNumber }
  }

  public func name(for text: String) -> String {
    let finder = try? NSDataDetector(
      types: NSTextCheckingResult.CheckingType.date.rawValue
        | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
        | NSTextCheckingResult.CheckingType.link.rawValue)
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
      case .phoneNumber: "phone number"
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
