import CoreGraphics
import Foundation

// Words that are blacked out in one place and still stand in another.
//
// That can be what someone wants: a name is covered in a letter, and stays under the signature. So
// the last look doesn't stop such a copy, it says so, and the person decides. But it lets words pass
// only where someone found them on the page beforehand, where they can be seen, and where no black
// is. Everywhere else they are something that was left behind.

extension LastLook {
  /// Where the words of a black area are written on a page, as whoever read the page found them.
  public struct Place: Equatable, Sendable {
    public var page: Page.ID
    /// On the page as it is seen: one area for each line or each word.
    public var areas: [CGRect]
    /// What it is called that was looked for.
    public var text: String
    /// The words that the page has of it.
    public var said: String
    /// Whether that is all of it.
    public var isWhole: Bool

    public init(page: Page.ID, areas: [CGRect], text: String, said: String = "", isWhole: Bool = true) {
      self.page = page
      self.areas = areas
      self.text = text
      self.said = said
      self.isWhole = isWhole
    }
  }

  /// Every place among the words of a page that says something of it. It looks in the same
  /// way as the last look does, so it misses none that would stop a copy.
  ///
  /// - Parameter areas: Where a word stands. It is only asked for the words that matter, because measuring takes the time.
  /// - Returns: Nil if one of them has no place.
  static func places(
    of held: [HeldText], on page: Page.ID, among words: [String], areas: (Int) -> [CGRect]?
  ) -> [Place]? {
    // *front-door* is one word on the page and two to look for.
    var said = HeldText.Said()
    var pieces: [Int] = []
    for (index, word) in words.enumerated() {
      for part in HeldText.Said.parts(of: word) { said.add(part) }
      pieces += Array(repeating: index, count: said.words.count - pieces.count)
    }
    var places: [Place] = []
    for held in held {
      for found in held.places(among: said) {
        let whole = Set(pieces[found.words]).sorted()
        let all = whole.compactMap(areas)
        guard all.count == whole.count else { return nil }
        places.append(
          Place(
            page: page, areas: all.flatMap(\.self), text: held.original,
            said: whole.map { words[$0] }.joined(separator: " "),
            isWhole: found.isWhole))
      }
    }
    return places
  }

  static func places(of held: [HeldText], on page: Page.ID, among words: [FoundWord]) -> [Place] {
    places(of: held, on: page, among: words.map(\.text)) { words[$0].areas } ?? []
  }
}

/// The places where the words of one black area may be left, for each page.
struct LeftPlaces: Sendable {
  struct OnPage: Sendable {
    /// Where someone found them beforehand.
    var found: [LastLook.Place] = []
    /// A name is also read in a signature, which nobody can say before it is drawn.
    var signatures: [CGRect] = []

    var isEmpty: Bool { found.isEmpty && signatures.isEmpty }
  }

  /// What the request says about all of its pages, for looking up. There can be thousands of words to look for.
  struct Asked {
    /// Where the pages of the copy say any of the words that are hidden, by what was looked for.
    let places: [String: [LastLook.Place]]
    let black: [Page.ID: [CGRect]]
    /// The ones that no black touches.
    let signatures: [Page.ID: [CGRect]]

    init(_ request: LastLook.Request) {
      places = Dictionary(
        grouping: request.hidden.places(on: request.pages).filter { !$0.areas.isEmpty }, by: \.text)
      let black = Dictionary(
        request.pages.map { ($0.id, $0.marks.compactMap { $0.blackout?.area }) }, uniquingKeysWith: { $1 })
      self.black = black
      signatures = request.pages.reduce(into: [:]) { all, page in
        let open = page.marks.filter(\.isSignature).map(\.frame)
          .filter { !LeftPlaces.touches(black[page.id] ?? [], $0) }
        if !open.isEmpty { all[page.id] = open }
      }
    }
  }

  /// How much further than the words a black area reaches, because it was drawn with some room.
  private static let room = (across: 1.5, up: 0.2)

  private var pages: [Page.ID: OnPage] = [:]
  /// Someone found the words, and no black lies on any of them. That isn't a choice, it is a mistake.
  private(set) var isMissed = false

  /// Only if the words really are under black somewhere. An area that says what it covers and lies
  /// beside it was a mistake, and no reason to let the words pass.
  ///
  /// - Parameter isElsewhere: The black area isn't on what is copied: it was cut off, or is on a page that isn't in this
  ///   copy. Nobody can look there whether it lies on the words.
  init(_ held: HeldText, in asked: Asked, isElsewhere: Bool) {
    let black = asked.black
    let all = asked.places[held.original] ?? []
    let isCovered =
      isElsewhere
      || all.contains { place in
        place.areas.allSatisfy { area in (black[place.page] ?? []).contains { $0.hidesPart(of: area) } }
      }
    isMissed = !all.isEmpty && !isCovered
    guard isCovered else { return }
    for place in all {
      let near = black[place.page] ?? []
      guard let left = place.without({ Self.touches(near, $0) }, of: held) else { continue }
      pages[place.page, default: OnPage()].found.append(left)
    }
    // Nobody signs with a number.
    if !held.original.contains(where: \.isNumber) {
      for (page, signatures) in asked.signatures { pages[page, default: OnPage()].signatures = signatures }
    }
  }

  var isEmpty: Bool { pages.isEmpty }
  func on(_ page: Page.ID) -> OnPage { pages[page] ?? OnPage() }

  private static func touches(_ black: [CGRect], _ area: CGRect) -> Bool {
    let words = area.insetBy(
      dx: min(room.across, area.width * 0.2), dy: area.height * room.up)
    return black.contains { $0.intersects(words) }
  }
}

extension LastLook.Place {
  /// What can be read beside the black: *Ellis*, if somebody has covered only *Nora* of it. Nil if that says nothing.
  fileprivate func without(_ isCovered: (CGRect) -> Bool, of held: HeldText) -> LastLook.Place? {
    let left = areas.indices.filter { !isCovered(areas[$0]) }
    guard left.count < areas.count else { return self }
    let words = said.split(separator: " ")
    // Otherwise nobody can say which area belongs to which word.
    guard words.count == areas.count else { return nil }
    var place = self
    (place.areas, place.said) = (left.map { areas[$0] }, left.map { String(words[$0]) }.joined(separator: " "))
    place.isWhole = false
    return held.isFound(in: place.said) ? place : nil
  }
}

extension [LastLook.Place] {
  /// Without those that say a part of something where all of something else stands: *Ellis* of *Nora Ellis, Director* in
  /// *Nora Ellis*.
  public var withoutPartsOfOthers: [LastLook.Place] {
    let whole = filter(\.isWhole)
    return filter { place in
      place.isWhole
        || !whole.contains { other in
          other.page == place.page && place.areas.allSatisfy { area in other.areas.contains { $0 == area } }
        }
    }
  }
}
