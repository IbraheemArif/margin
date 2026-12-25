import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// What somebody left readable on purpose. It begins without a tick in every later look, until somebody ticks it.
///
/// A detail that was left as a whole is known by its words, so it stays without a tick on a page that is added later too. If
/// some of it is black, only the places are known that were left out or put back, and any other one begins with a tick:
/// whoever covers seven of eight wants the name gone. In doubt it is ticked.
///
/// It lives as long as the window of the document, and is never written down.
struct LeftReadable: Sendable {
  /// One place, as the file of its page has it, so that it is the same one after the page was turned or cropped.
  struct Place: Sendable {
    let page: Page.ID
    /// A page that was laid straight is another picture, and nobody knows where something is on that.
    let isReplaced: Bool
    let area: CGRect
    /// What was typed is known by itself, also if it was moved.
    var typed: Mark.ID?
    /// What it says. Nil if only the black over it is known.
    var words: String?
    let kind: PrivateKind

    init(_ area: CGRect, on page: Page, _ kind: PrivateKind) {
      (self.page, isReplaced, self.kind) = (page.id, page.hasOriginal, kind)
      self.area = area.applying(page.fromFile.inverted())
    }

    init(_ place: FoundPlace, area: Int = 0, on page: Page, _ kind: PrivateKind) {
      self.init(place.areas.indices.contains(area) ? place.areas[area] : .null, on: page, kind)
      (typed, words) = (place.mark, place.text)
    }

    /// Whether it is certainly this one.
    fileprivate func isSame(as other: FoundPlace, on page: Page) -> Bool {
      guard page.id == self.page, page.hasOriginal == isReplaced, isThere(other, on: page) else { return false }
      return words.map { plain($0, kind) == plain(other.text, kind) } ?? true
    }

    private func isThere(_ other: FoundPlace, on page: Page) -> Bool {
      if let typed { return typed == other.mark }
      let toFile = page.fromFile.inverted()
      return other.areas.contains { one in
        let one = one.applying(toFile)
        return area.contains(CGPoint(x: one.midX, y: one.midY)) && one.contains(CGPoint(x: area.midX, y: area.midY))
      }
    }
  }

  /// A detail that was left as a whole, with all ways in which it was written.
  private struct Whole {
    var text: String
    var ways: Set<String>
  }

  private var wholes: [Int: Whole] = [:]
  private var places: [Int: Place] = [:]
  /// For both of them.
  private var nextNumber = 0
  /// What was put back, by the black area that was there. Undo makes it black again.
  private var putBack: [Mark.ID: (place: Place, isUndone: Bool)] = [:]
  /// What each black area from the list is over.
  private var made: [Mark.ID: Place] = [:]
  /// The pages that somebody has seen the list of.
  private var seen: Set<Page.ID> = []
  /// Something was blacked out beside kinds that begin off, so these were left on purpose.
  private var isLater = false

  // MARK: In a new list

  /// What of a list was left before.
  struct Known: Sendable {
    /// Nothing that usually begins off is ticked any more.
    fileprivate(set) var isLater = false
    /// The entries that begin without a tick, with the detail that each belongs to.
    fileprivate(set) var left: [(detail: Int, entry: Int)] = []
    /// Which ones that were left as a whole a detail is.
    fileprivate var wholes: [Int: [Int]] = [:]
    /// Which places that were left out or put back an entry is.
    fileprivate var places: [Int: (left: [Int], back: [Mark.ID])] = [:]
    /// The details of which something is black, also on a page that isn't in the copy now.
    fileprivate var black: Set<Int> = []
  }

  /// - Parameters:
  ///   - pages: As they are now.
  ///   - isThere: Whether a mark is in the document.
  func known(in findings: PrivateFindings, on pages: [Page.ID: Page], isThere: (Mark.ID) -> Bool) -> Known {
    var known = Known(isLater: isLater)
    guard !wholes.isEmpty || !places.isEmpty || !made.isEmpty || !putBack.isEmpty else { return known }
    let texts = Dictionary(grouping: wholes.keys) { wholes[$0]?.text ?? "" }
    let ways = Dictionary(grouping: wholes.flatMap { id, whole in whole.ways.map { (way: $0, id: id) } }, by: \.way)
    var black: Set<String> = []
    for (mark, place) in made where isThere(mark) {
      if let words = place.words { black.insert(plain(words, place.kind)) }
    }
    let left = Dictionary(grouping: places, by: \.value.page)
    let back = Dictionary(grouping: putBack.filter { !$0.value.isUndone }, by: \.value.place.page)

    for (index, detail) in findings.details.enumerated() {
      let own = Self.ways(of: detail)
      if findings.partlyBlack.contains(index) || !black.isDisjoint(with: own) { known.black.insert(index) }
      // The same words, or the whole of a name among the ways in which the other one is written. A family name that both
      // have doesn't make one of them the other.
      let same = Set(ways[plain(detail.text, detail.kind), default: []].map(\.id) + own.flatMap { texts[$0] ?? [] })
      if !same.isEmpty { known.wholes[index] = same.sorted() }
      let entries = findings.entries(of: index)
      var (isKnown, areAllKnown) = (false, true)
      for entry in entries {
        let place = findings.places[findings.place(entry)].place
        let (left, back) = (left[place.page] ?? [], back[place.page] ?? [])
        guard let page = pages[place.page], !left.isEmpty || !back.isEmpty else {
          if seen.contains(place.page) { areAllKnown = false }
          continue
        }
        let which = (
          left: left.filter { $0.value.isSame(as: place, on: page) }.map(\.key),
          back: back.filter { $0.value.place.isSame(as: place, on: page) }.map(\.key)
        )
        if which.left.isEmpty, which.back.isEmpty {
          if seen.contains(place.page) { areAllKnown = false }
        } else {
          (isKnown, known.places[entry]) = (true, which)
        }
      }
      // If nothing of it is black any more, and every place that somebody has seen is one of these, all of it was left.
      let isWhole = !same.isEmpty || isKnown && areAllKnown && !known.black.contains(index)
      known.left += entries.filter { isWhole || known.places[$0] != nil }.map { (index, $0) }
    }
    return known
  }

  // MARK: What somebody does

  /// *Black out* was pressed.
  ///
  /// - Parameter pages: As they were when the list was made.
  mutating func follow(_ choice: PrivateChoice, on pages: [Page.ID: Page]) {
    keep(choice, on: pages, isDone: true)
    isLater = isLater || choice.findings.hasPrivate
    seen.formUnion(pages.keys)
  }

  /// After that these areas are black.
  mutating func made(_ marks: [Mark.ID: Place]) { made.merge(marks) { $1 } }

  /// The list was closed without that. Only what was ticked in it counts.
  mutating func leave(_ choice: PrivateChoice, on pages: [Page.ID: Page]) {
    if !wholes.isEmpty || !places.isEmpty || !putBack.isEmpty { keep(choice, on: pages, isDone: false) }
  }

  /// Black from the list was taken away again by hand.
  ///
  /// - Parameters:
  ///   - place: Where it was, for black that was there when the document was opened.
  ///   - pages: All that are there. Whoever has never seen a list sees the document as it is.
  mutating func uncover(_ mark: Mark.ID, at place: Place, among pages: some Sequence<Page.ID>) {
    putBack[mark] = (made[mark] ?? place, false)
    if seen.isEmpty { seen = Set(pages) }
  }

  /// Undo or Redo was pressed.
  mutating func step(isBack: Bool, in packet: Packet) {
    for (mark, one) in putBack where one.isUndone != isBack && packet.keeps(mark) == isBack {
      putBack[mark]?.isUndone = isBack
    }
  }

  private mutating func keep(_ choice: PrivateChoice, on pages: [Page.ID: Page], isDone: Bool) {
    let (findings, known) = (choice.findings, choice.known)
    for (index, detail) in findings.details.enumerated() {
      let (entries, taken) = (findings.entries(of: index), choice.takenCount(of: index))
      let before = known.wholes[index] ?? []
      // All of it goes, or nothing was done about it in a list that was only looked at.
      let hasNews = isDone ? taken < entries.count && (choice.isAll || detail.beginsOn) : taken > 0
      guard hasNews || !before.isEmpty || !known.places.isEmpty, isDone || taken > 0 else { continue }
      let old = before.compactMap { wholes.removeValue(forKey: $0) }
      if isDone, hasNews || !old.isEmpty, taken == 0,
        !old.isEmpty || !findings.partlyBlack.contains(index) && !known.black.contains(index)
      {
        wholes[nextNumber] = Whole(
          text: plain(detail.text, detail.kind), ways: old.reduce(into: Self.ways(of: detail)) { $0.formUnion($1.ways) }
        )
        nextNumber += 1
        continue
      }
      for entry in entries {
        let (number, which) = (findings.place(entry), known.places[entry])
        if choice.isTaken(entry) {
          for one in which?.left ?? [] { places[one] = nil }
          for one in which?.back ?? [] { putBack[one] = nil }
        } else if which == nil, !choice.isCovered(number), isDone && hasNews || !old.isEmpty {
          let place = findings.places[number].place
          guard let page = pages[place.page] else { continue }
          places[nextNumber] = Place(place, on: page, detail.kind)
          nextNumber += 1
        }
      }
    }
  }

  // MARK: Telling them apart

  private static func ways(of detail: PrivateDetail) -> Set<String> {
    Set(Set(detail.places.map(\.text) + [detail.text]).map { plain($0, detail.kind) }).subtracting([""])
  }
}

/// Without accents, capitals and all signs that stand between letters. An amount and a date keep theirs, because without them
/// each would be a number.
private func plain(_ text: String, _ kind: PrivateKind) -> String {
  let small = Token.small(text)
  if [.amount, .date].contains(kind) { return small.filter { !$0.isWhitespace } }
  let letters = small.filter { $0.isLetter || $0.isNumber }
  return letters.isEmpty ? small : letters
}
