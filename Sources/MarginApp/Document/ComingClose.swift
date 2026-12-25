import CoreGraphics
import MarginCore

// What the paper comes close to while somebody goes through the blanks: each blank with the words printed for it.

extension DocumentModel {
  func closeStop(at place: BlankPlace) -> CloseStop? { closeStops(at: [place]).first }

  /// The blanks with their labels, as far as the words of their pages are read. A label says how large the print is, and
  /// where to look besides the blank itself.
  func closeStops(at places: [BlankPlace]) -> [CloseStop] {
    var printed: [Page.ID: [PrintedWord]] = [:]
    return places.compactMap { place in
      guard let blank = blank(at: place), let page = page(place.page) else { return nil }
      let words = printed[place.page] ?? texts.words(on: page).map(PrintedWord.init)
      printed[place.page] = words
      let label = Self.label(blank.name, near: blank.area, among: words)
      return CloseStop(
        page: place.page, blank: blank.area, label: label?.area, print: label?.print ?? blank.writing?.size)
    }
  }

  /// A word of a page as it is compared with the name of a blank.
  private struct PrintedWord {
    let said: String
    let area: CGRect
    let line: Int
    let print: CGFloat

    init(_ word: PageWord) {
      said = Self.plain(word.text)
      (area, line) = (word.area, word.line)
      print = word.style?.size ?? word.area.height * 0.82
    }

    static func plain(_ text: String) -> String {
      text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
  }

  /// Further than this from its blank, in points of the page, the same words are another label.
  private static let nearest: CGFloat = 90

  /// Where the name of a blank is printed: the nearest place where its words stand one after another in a line.
  private static func label(
    _ name: String, near blank: CGRect, among words: [PrintedWord]
  ) -> (area: CGRect, print: CGFloat)? {
    let asked = name.split(whereSeparator: \.isWhitespace).map { PrintedWord.plain(String($0)) }.filter { !$0.isEmpty }
    guard let first = asked.first, words.count >= asked.count else { return nil }
    var best: (area: CGRect, print: CGFloat, away: CGFloat)?
    for start in 0...(words.count - asked.count) where words[start].said == first {
      let run = words[start..<start + asked.count]
      guard zip(run, asked).allSatisfy({ $0.said == $1 && $0.line == words[start].line }) else { continue }
      let area = run.dropFirst().reduce(words[start].area) { $0.union($1.area) }
      let away = hypot(
        max(area.minX - blank.maxX, blank.minX - area.maxX, 0), max(area.minY - blank.maxY, blank.minY - area.maxY, 0))
      if away <= nearest, away < best?.away ?? .infinity { best = (area, words[start].print, away) }
    }
    return best.map { ($0.area, $0.print) }
  }
}
