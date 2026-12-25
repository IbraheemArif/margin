import CoreGraphics
import Foundation
import MarginCore
import PDFKit

/// Where some letters of a word stand, for whoever covers the number of *Client:4471093* and not its label.
extension PDFKitReader {
  public func places(of parts: [PartOfWord], on page: Page) async -> [WordPart?] {
    let unknown = parts.map { _ in WordPart?.none }
    guard !parts.isEmpty, !isScan(page), let (file, index) = page.source else { return unknown }
    return file.withLentPage(index) { lent in
      // The words are cut and measured in one way, whoever asks.
      let read = read(page, lent: lent, areStyled: false) { _ in true }
      guard let words = read.words else { return unknown }
      let content = lent.page
      let text = (content.string ?? "") as NSString
      let equal = Dictionary(grouping: words.indices) { words[$0].text }
      var letters = LetterShapes(content, saying: text, zip(read.ranges, words).map { ($0, $1.area, $1.line) })
      return parts.map { part in
        // Where lines touch each other, equal words in several of them can be said to stand in the same place. Then nobody
        // knows which of them is meant.
        let here = (equal[part.word.text] ?? []).filter { words[$0].area.isAbout(part.word.area) }
        guard here.count == 1, words[here[0]].sizes.isEmpty else { return nil }
        return Self.place(
          of: part.letters, in: words[here[0]], as: read.ranges[here[0]], saying: text, on: content, page.fromFile,
          &letters)
      }
    } ?? unknown
  }

  /// Nil if one of the letters has no place, or if the others of the word reach into these.
  private static func place(
    of part: Range<Int>, in word: PageWord, as range: NSRange, saying text: NSString, on page: PDFPage,
    _ place: CGAffineTransform, _ letters: inout LetterShapes
  ) -> WordPart? {
    let said = word.text
    guard text.substring(with: range) == said, !part.isEmpty, part.upperBound <= said.count, word.letters != nil else {
      return nil
    }
    let (from, to) = (
      said.index(said.startIndex, offsetBy: part.lowerBound).utf16Offset(in: said),
      said.index(said.startIndex, offsetBy: part.upperBound).utf16Offset(in: said)
    )
    func piece(_ from: Int, _ to: Int) -> (box: CGRect, ink: CGRect)? {
      let some = NSRange(location: range.location + from, length: to - from)
      var sizes: ClosedRange<CGFloat>?
      guard let box = page.selection(for: some)?.bounds(for: page), !box.isEmpty,
        let ink = letters.reach(of: some, in: box, sizes: &sizes)
      else { return nil }
      return (box.applying(place), ink.applying(place))
    }
    guard let here = piece(from, to) else { return nil }
    for (from, to) in [(0, from), (to, range.length)] where to > from {
      guard let other = piece(from, to) else { return nil }
      // Two letters can lean over each other a little, and not more.
      let common = other.ink.intersection(here.ink)
      let room = min(word.area.width, word.area.height) * 0.2
      guard common.isNull || min(common.width, common.height) < room else { return nil }
    }
    // PDFKit says that some letters are as high as their line, and the word knows better.
    let area = here.box.intersection(word.area)
    return area.isEmpty ? nil : WordPart(area: area, letters: here.ink)
  }
}

extension CGRect {
  fileprivate func isAbout(_ other: CGRect) -> Bool {
    abs(minX - other.minX) < 0.5 && abs(minY - other.minY) < 0.5 && abs(width - other.width) < 0.5
      && abs(height - other.height) < 0.5
  }
}
