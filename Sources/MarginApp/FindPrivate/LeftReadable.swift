import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// What somebody left readable on purpose: a detail without a tick when *Black out* was pressed, a single place that was left
/// out, and what was put back. It begins without a tick in every later look, until somebody ticks it.
///
/// It goes by the words and not by where they stand, so it also holds on a page that was turned, or added since. It lives as
/// long as the window of the document, and is never written down.
struct LeftReadable: Sendable {
  /// What is written in one place, and as what it was found.
  struct Said: Sendable {
    let text: String
    let kind: PrivateKind
    init(_ text: String, _ kind: PrivateKind) { (self.text, self.kind) = (text, kind) }

    /// Without accents, capitals and all signs that stand between letters. An amount and a date keep theirs, because
    /// without them each would be a number.
    fileprivate var plain: String {
      let small = Token.small(text)
      if [.amount, .date].contains(kind) { return small.filter { !$0.isWhitespace } }
      let letters = small.filter { $0.isLetter || $0.isNumber }
      return letters.isEmpty ? small : letters
    }
  }

  /// A detail that was left as a whole, with all ways in which it was written.
  private struct Whole {
    var text: String
    var ways: Set<String>
  }

  /// A place among all on its page that say the same. If there are more or fewer of them now, nobody knows which it is.
  private struct Spot: Hashable {
    let page: Page.ID
    let words: String
    let number, count: Int
  }

  private struct PutBack {
    let page: Page.ID
    let words: Set<String>
    /// Undo has made it black again.
    var isUndone = false
  }

  private var wholes: [Int: Whole] = [:]
  private var nextWhole = 0
  /// What single places say that were left out.
  private var words: Set<String> = []
  /// Those that say the same or belong to the same detail, and were to be black. Undo can make them readable again.
  private var chosen: Set<Spot> = []
  private var putBack: [Mark.ID: PutBack] = [:]
  /// What each black area from the list was for. The area itself forgets its words when another one beside it goes, until
  /// its page was read again.
  private var made: [Mark.ID: Said] = [:]
  /// Something was blacked out beside kinds that begin off, so these were left on purpose.
  private(set) var isLater = false

  private var isEmpty: Bool { wholes.isEmpty && words.isEmpty && putBack.isEmpty }

  // MARK: In a new list

  /// What of a list was left before.
  struct Known: Sendable {
    /// The entries that begin without a tick, with the detail that each belongs to.
    fileprivate(set) var left: [(detail: Int, entry: Int)] = []
    /// The details that have to do with it, and which ones that were left as a whole they are.
    fileprivate var details: [Int: [Int]] = [:]
  }

  func known(in findings: PrivateFindings) -> Known {
    var known = Known()
    guard !isEmpty else { return known }
    let texts = Dictionary(grouping: wholes.keys) { wholes[$0]?.text ?? "" }
    let ways = Dictionary(grouping: wholes.flatMap { id, whole in whole.ways.map { (way: $0, id: id) } }, by: \.way)
    var back: [String: Set<Page.ID>] = [:]
    for one in putBack.values where !one.isUndone {
      for words in one.words { back[words, default: []].insert(one.page) }
    }
    for (index, detail) in findings.details.enumerated() {
      let own = Self.ways(of: detail)
      // The same words, or the whole of a name among the ways in which the other one is written. A family name that both
      // have doesn't make one of them the other.
      let same = Set(
        ways[Self.plain(detail.text, detail.kind), default: []].map(\.id) + own.flatMap { texts[$0] ?? [] })
      let pieces = detail.places.lazy.filter { $0.areas.count > 1 }.flatMap { Self.words(of: $0, detail.kind) }
      let isWord: (String) -> Bool = { words.contains($0) || back[$0] != nil }
      guard !same.isEmpty || own.contains(where: isWord) || pieces.contains(where: isWord) else { continue }
      known.details[index] = same.sorted()
      let spots = chosen.isEmpty ? [:] : Self.spots(of: detail)
      for entry in findings.entries(of: index) {
        let place = findings.places[findings.place(entry)].place
        let said = Self.words(of: place, detail.kind)
        let isBack = said.contains { back[$0]?.contains(place.page) == true }
        let isLeft = !same.isEmpty || said.contains(where: isWord)
        guard isBack || isLeft && spots[Self.key(place)].map(chosen.contains) != true else { continue }
        known.left.append((index, entry))
      }
    }
    return known
  }

  // MARK: What somebody does

  /// *Black out* was pressed.
  mutating func follow(_ choice: PrivateChoice, on pages: some Collection<Page.ID>) {
    isLater = isLater || choice.findings.hasPrivate
    keep(choice, isDone: true)
    // The list had all of it on its pages, with or without a tick.
    let pages = Set(pages)
    putBack = putBack.filter { !pages.contains($0.value.page) }
  }

  /// After that these areas are black.
  mutating func made(_ marks: [Mark.ID: Said]) { made.merge(marks) { $1 } }

  /// The list was closed without that. Only what was ticked in it counts.
  mutating func leave(_ choice: PrivateChoice) {
    if !isEmpty { keep(choice, isDone: false) }
  }

  /// Black from the list was taken away again by hand.
  ///
  /// - Parameter words: What it says now, for black that was there when the document was opened.
  mutating func uncover(_ mark: Mark.ID, on page: Page.ID, saying words: [Said]) {
    putBack[mark] = PutBack(page: page, words: Set((made[mark].map { [$0] } ?? words).map(\.plain)).subtracting([""]))
  }

  /// Undo or Redo was pressed.
  mutating func step(isBack: Bool, in packet: Packet) {
    for (mark, one) in putBack {
      if packet.keeps(mark) == isBack, one.isUndone != isBack { putBack[mark]?.isUndone = isBack }
    }
  }

  private mutating func keep(_ choice: PrivateChoice, isDone: Bool) {
    let findings = choice.findings
    var (ticked, left): (Set<String>, Set<String>) = ([], [])
    for (index, detail) in findings.details.enumerated() {
      let before = choice.known.details[index]
      let (count, taken) = (findings.entries(of: index).count, choice.takenCount(of: index))
      guard before != nil || isDone && taken < count && (choice.isAll || detail.beginsOn) else { continue }
      // Nothing was done about it in a list that was only looked at.
      guard isDone || taken > 0 else { continue }
      var whole: Whole?
      for id in before ?? [] {
        let old = wholes.removeValue(forKey: id)
        whole = Whole(text: old?.text ?? "", ways: (whole?.ways ?? []).union(old?.ways ?? []))
      }
      // Nearly always nothing of it is or was black, and then nobody has to know the places.
      let isUntouched = taken == 0 && chosen.isEmpty && detail.places.count == count
      let spots = isUntouched ? [:] : Self.spots(of: detail)
      var open: Set<Spot> = []
      for entry in isUntouched ? 0..<0 : findings.entries(of: index) {
        let place = findings.places[findings.place(entry)].place
        let said = Self.words(of: place, detail.kind)
        let spot = spots[Self.key(place)]
        if choice.isTaken(entry) {
          ticked.formUnion(said)
          if let spot { chosen.insert(spot) }
        } else {
          if let spot { open.insert(spot) }
          guard taken > 0, !choice.isCovered(findings.place(entry)) else { continue }
          if isDone || whole != nil || !words.isDisjoint(with: said) { left.formUnion(said) }
        }
      }
      if isDone { chosen.subtract(open) }
      if taken == 0 {
        // What is black of it already was chosen, and only what is still there is left.
        if detail.places.count > count { chosen.formUnion(Set(spots.values).subtracting(open)) }
        wholes[nextWhole] = Whole(
          text: Self.plain(detail.text, detail.kind), ways: Self.ways(of: detail).union(whole?.ways ?? []))
        nextWhole += 1
      }
    }
    words = words.subtracting(ticked).union(left)
    putBack = putBack.filter { $0.value.words.isDisjoint(with: ticked) }
  }

  // MARK: Telling them apart

  private static func plain(_ text: String, _ kind: PrivateKind) -> String { Said(text, kind).plain }

  /// What goes on in the next line is black in two pieces, and each can be put back.
  private static func words(of place: FoundPlace, _ kind: PrivateKind) -> Set<String> {
    Set(([place.text] + (place.areas.count > 1 ? place.lines : [])).map { plain($0, kind) }).subtracting([""])
  }

  private static func ways(of detail: PrivateDetail) -> Set<String> {
    Set(Set(detail.places.map(\.text) + [detail.text]).map { plain($0, detail.kind) }).subtracting([""])
  }

  private struct Key: Hashable {
    let page: Page.ID
    let area: CGRect
  }
  private static func key(_ place: FoundPlace) -> Key { Key(page: place.page, area: place.areas.first ?? .null) }

  /// Which each of its places is, also of those that are black.
  private static func spots(of detail: PrivateDetail) -> [Key: Spot] {
    struct Same: Hashable {
      let page: Page.ID
      let words: String
    }
    let groups = Dictionary(grouping: detail.places) { Same(page: $0.page, words: plain($0.text, detail.kind)) }
    return groups.reduce(into: [:]) { spots, group in
      let places = group.value.sorted { $0.order < $1.order }
      for (number, place) in places.enumerated() {
        spots[key(place)] = Spot(
          page: group.key.page, words: group.key.words, number: number, count: places.count)
      }
    }
  }
}
