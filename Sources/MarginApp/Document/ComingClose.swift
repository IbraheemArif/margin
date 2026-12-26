import CoreGraphics
import MarginCore

// What the paper comes close to while somebody goes through the blanks: each blank with the words printed for it.

extension DocumentModel {
  func closeStop(at place: BlankPlace) -> CloseStop? { closeStops(at: [place]).first }

  /// The blanks with their labels, as far as the words of their pages are read, and with how far what is proposed for
  /// them reaches. A label says how large the print is, and where to look besides the blank itself.
  func closeStops(at places: [BlankPlace]) -> [CloseStop] {
    var printed: [Page.ID: [PrintedWord]] = [:]
    let proposed = Dictionary(fillable.map { ($0.place, $0.value) }, uniquingKeysWith: { first, _ in first })
    return places.compactMap { place in
      guard let blank = blank(at: place), let page = page(place.page) else { return nil }
      // As far as the letters of what is proposed go, from where the blank begins.
      let reach = proposed[place].flatMap { value in
        engines.forms.placement(of: value, in: blank, on: page).carets.map(\.maxX).max().map { $0 - blank.area.minX }
      }
      let words = printed[place.page] ?? texts.words(on: page).map(PrintedWord.init)
      printed[place.page] = words
      let label = Self.label(blank.name, near: blank.area, among: words)
      return CloseStop(
        page: place.page, blank: blank.area, label: label?.area, print: label?.print ?? blank.writing?.size,
        reach: reach)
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

  /// A label stands beside its blank in the same row, as far away as the column of labels is from that of the blanks, or
  /// right over or under it.
  private static let beside: CGFloat = 240
  private static let overOrUnder: CGFloat = 30

  /// Where the name of a blank is printed: the nearest place where its words stand one after another in a line, and
  /// nothing else stands right before or after them.
  private static func label(
    _ name: String, near blank: CGRect, among words: [PrintedWord]
  ) -> (area: CGRect, print: CGFloat)? {
    let asked = name.split(whereSeparator: \.isWhitespace).map { PrintedWord.plain(String($0)) }.filter { !$0.isEmpty }
    guard let first = asked.first, words.count >= asked.count else { return nil }
    var best: (area: CGRect, print: CGFloat, away: CGFloat)?
    for start in 0...(words.count - asked.count) where words[start].said == first {
      let end = start + asked.count
      let run = words[start..<end]
      guard zip(run, asked).allSatisfy({ $0.said == $1 && $0.line == words[start].line }) else { continue }
      // *Postcode* isn't the end of *City and postcode*.
      func goesOn(_ before: Int, _ after: Int) -> Bool {
        guard words.indices.contains(before), words.indices.contains(after), words[before].line == words[after].line
        else { return false }
        return words[after].area.minX - words[before].area.maxX < words[after].area.height
      }
      if goesOn(start - 1, start) || goesOn(end - 1, end) { continue }
      let area = run.dropFirst().reduce(words[start].area) { $0.union($1.area) }
      let across = max(area.minX - blank.maxX, blank.minX - area.maxX, 0)
      let down = max(area.minY - blank.maxY, blank.minY - area.maxY, 0)
      guard down < 1 ? across <= beside : across < 1 && down <= overOrUnder else { continue }
      let away = across + down * 4
      if away < best?.away ?? .infinity { best = (area, words[start].print, away) }
    }
    return best.map { ($0.area, $0.print) }
  }
}
