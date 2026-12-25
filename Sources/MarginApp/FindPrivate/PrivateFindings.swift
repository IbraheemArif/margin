import CoreGraphics
import MarginCore
import MarginUI

/// Everything that was found, as the list and the pages show it. It is made once, away from the main thread, because a long
/// document can have a hundred thousand places, and nothing in it changes after that.
final class PrivateFindings: Sendable, Equatable {
  /// Kind by kind, and in each what stands there most often first.
  let details: [PrivateDetail]
  /// Which of them are of a kind.
  let kinds: [PrivateKind: Range<Int>]
  /// All places of all of them in the order of the pages, each once.
  let places: [PrivatePlace]
  /// Those that go on in another line.
  let longPlaces: [Int]
  /// Where those of a page are among them.
  let onPage: [Page.ID: Range<Int>]
  /// The places of each detail, one detail after another, as numbers in `places`.
  private let entries: [Int]
  private let starts: [Int]
  /// The details that have a place, and which entry it is there. Only a family name belongs to several.
  let owners: [[(detail: Int, entry: Int)]]

  static func == (a: PrivateFindings, b: PrivateFindings) -> Bool { a === b }

  /// - Parameters:
  ///   - pages: All pages in their order.
  ///   - black: What is black on them already. Nobody has to look at that once more.
  init(_ found: [PrivateDetail], on pages: [Page.ID], black: [Page.ID: [CGRect]] = [:]) {
    let numbers = Dictionary(pages.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    let ranks = Dictionary(uniqueKeysWithValues: PrivateKind.allCases.enumerated().map { ($1, $0) })
    struct Entry {
      var detail: Int
      var place: FoundPlace
      var page: Int
    }
    var open: [Entry] = []
    for (index, detail) in found.enumerated() {
      for place in detail.places {
        guard let page = numbers[place.page] else { continue }
        if let black = black[place.page], place.isHidden(under: black) { continue }
        open.append(Entry(detail: index, place: place, page: page))
      }
    }
    open.sort { ($0.page, $0.place.order, $0.detail) < ($1.page, $1.place.order, $1.detail) }

    /// Two details can have the same words.
    struct Spot: Hashable {
      let page: Int
      let area: CGRect
      let isTyped: Bool
    }
    var (places, spots): ([PrivatePlace], [Spot: Int]) = ([], [:])
    var placesOf: [[Int]] = Array(repeating: [], count: found.count)
    for one in open {
      let spot = Spot(page: one.page, area: one.place.areas.first ?? .null, isTyped: one.place.mark != nil)
      let detail = found[one.detail]
      if let place = spots[spot] {
        if placesOf[one.detail].last != place { placesOf[one.detail].append(place) }
        if detail.beginsOn { places[place].beginsOn = true }
      } else {
        spots[spot] = places.count
        placesOf[one.detail].append(places.count)
        places.append(PrivatePlace(kind: detail.kind, place: one.place, beginsOn: detail.beginsOn))
      }
    }
    var ranges: [Page.ID: Range<Int>] = [:]
    for (index, item) in places.enumerated() {
      ranges[item.place.page] = (ranges[item.place.page]?.lowerBound ?? index)..<index + 1
    }

    let order = found.indices.filter { !placesOf[$0].isEmpty }.map { index in
      (index: index, key: (ranks[found[index].kind] ?? 0, -placesOf[index].count, placesOf[index][0], index))
    }.sorted { $0.key < $1.key }.map(\.index)
    var (entries, starts, kinds): ([Int], [Int], [PrivateKind: Range<Int>]) = ([], [], [:])
    var owners: [[(detail: Int, entry: Int)]] = Array(repeating: [], count: places.count)
    for (detail, index) in order.enumerated() {
      starts.append(entries.count)
      for place in placesOf[index] {
        owners[place].append((detail, entries.count))
        entries.append(place)
      }
      kinds[found[index].kind] = (kinds[found[index].kind]?.lowerBound ?? detail)..<detail + 1
    }
    (details, self.places, onPage) = (order.map { found[$0] }, places, ranges)
    longPlaces = places.indices.filter { places[$0].place.areas.count > 1 }
    (self.entries, self.starts, self.kinds, self.owners) = (entries, starts + [entries.count], kinds, owners)
  }

  var isEmpty: Bool { places.isEmpty }
  var entryCount: Int { entries.count }

  /// The entries of a detail.
  func entries(of detail: Int) -> Range<Int> { starts[detail]..<starts[detail + 1] }
  func entries(of kind: PrivateKind) -> Range<Int> {
    guard let range = kinds[kind] else { return 0..<0 }
    return starts[range.lowerBound]..<starts[range.upperBound]
  }
  /// The number of a place among those of its detail.
  func place(_ entry: Int) -> Int { entries[entry] }

  /// As it stands in the list. Some numbers say nothing without the word before them.
  func words(of detail: Int) -> String {
    let detail = details[detail]
    return (detail.label.map { $0 + " " } ?? "") + detail.text
  }
}

/// What of it will be black. Each detail takes its places or leaves them, and a place is black if one of them takes it.
struct PrivateChoice: Equatable {
  let findings: PrivateFindings
  /// Whether a detail takes one of its places, by the entry.
  private var takes: [Bool]
  /// How many of its places each detail takes, and of each place how many take it.
  private(set) var taken: [Int]
  private var takers: [Int]
  private(set) var coveredCount = 0

  /// - Parameter all: Also what usually begins off, because nothing else was found.
  init(_ findings: PrivateFindings, all: Bool? = nil) {
    self.findings = findings
    let all = all ?? !findings.details.contains { $0.beginsOn }
    takes = Array(repeating: false, count: findings.entryCount)
    taken = Array(repeating: 0, count: findings.details.count)
    takers = Array(repeating: 0, count: findings.places.count)
    for (index, detail) in findings.details.enumerated() where all || detail.beginsOn { set(index, true) }
  }

  // MARK: Asking

  func isCovered(_ place: Int) -> Bool { takers[place] > 0 }
  var covered: [PrivatePlace] { findings.places.indices.filter(isCovered).map { findings.places[$0] } }
  /// What goes on in the next line makes two black areas.
  var coveredAreaCount: Int {
    coveredCount
      + findings.longPlaces.reduce(0) { $0 + (isCovered($1) ? findings.places[$1].place.areas.count - 1 : 0) }
  }

  func tick(of detail: Int) -> PrivateList.Tick {
    taken[detail] == 0 ? .none : taken[detail] == findings.entries(of: detail).count ? .all : .some
  }

  func tick(of kind: PrivateKind) -> PrivateList.Tick {
    let count = takenCount(of: kind)
    return count == 0 ? .none : count == findings.entries(of: kind).count ? .all : .some
  }

  func takenCount(of kind: PrivateKind) -> Int { (findings.kinds[kind] ?? 0..<0).reduce(0) { $0 + taken[$1] } }

  /// Whether it is marked on its page: what will be black, and what was left out of something that is. Of a kind of which
  /// nothing is wanted there is nothing to see, but for what somebody looks at.
  func isMarked(_ place: Int, looking detail: Int? = nil) -> Bool {
    isCovered(place)
      || findings.owners[place].contains { owner in
        owner.detail == detail || taken[owner.detail] > 0
          || findings.details[owner.detail].beginsOn && takenCount(of: findings.details[owner.detail].kind) > 0
      }
  }

  var chosen: PrivateList.Chosen {
    var (details, isWhole): (Int, Bool) = (0, true)
    var staying: [Words.Staying] = []
    for kind in PrivateKind.allCases {
      guard let range = findings.kinds[kind] else { continue }
      let ticks = range.map(tick)
      details += ticks.count { $0 != .none }
      if ticks.contains(.some) { isWhole = false }
      let left = ticks.count { $0 != .all }
      guard left > 0 else { continue }
      let isAll = ticks.allSatisfy { $0 == .none } && (!kind.isUsuallyPrivate || left > 1)
      staying.append(Words.Staying(kind, count: isAll ? nil : left))
    }
    return PrivateList.Chosen(details: details, places: coveredCount, isWhole: isWhole, staying: staying)
  }

  // MARK: Choosing

  private mutating func set(_ detail: Int, _ isTaken: Bool) {
    for entry in findings.entries(of: detail) where takes[entry] != isTaken { set(entry: entry, of: detail, isTaken) }
  }

  private mutating func set(entry: Int, of detail: Int, _ isTaken: Bool) {
    guard takes[entry] != isTaken else { return }
    let place = findings.place(entry)
    takes[entry] = isTaken
    taken[detail] += isTaken ? 1 : -1
    takers[place] += isTaken ? 1 : -1
    if takers[place] == (isTaken ? 1 : 0) { coveredCount += isTaken ? 1 : -1 }
  }

  /// All of it goes, or if all of it goes already, none.
  mutating func toggle(detail: Int) { set(detail, tick(of: detail) != .all) }

  mutating func toggle(kind: PrivateKind) {
    let isTaken = tick(of: kind) != .all
    for detail in findings.kinds[kind] ?? 0..<0 { set(detail, isTaken) }
  }

  /// Only this one place, for everybody whose it is.
  mutating func toggle(place: Int) {
    let isTaken = !isCovered(place)
    for owner in findings.owners[place] { set(entry: owner.entry, of: owner.detail, isTaken) }
  }
}
