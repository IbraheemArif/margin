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
    /// What was looked for, out of `heldWords`.
    public var text: String

    public init(page: Page.ID, areas: [CGRect], text: String) {
      self.page = page
      self.areas = areas
      self.text = text
    }
  }

  /// What has to be looked for on every page before the last look: the words under each black area, also
  /// where that was cut off, and every part of them that gives something away by itself, such as a long number.
  ///
  /// Words of three letters or fewer are found everywhere and mean nothing.
  public static func heldWords(on pages: [Page]) -> [String] {
    heldWords(in: pages.flatMap(\.coveredWords))
  }

  public static func heldWords(in texts: [String]) -> [String] {
    var seen: Set<String> = []
    return texts.map(HeldText.init).filter { !$0.isShort }
      .flatMap { [$0.original] + $0.tellingParts }
      .filter { seen.insert($0).inserted }
  }

  /// Every place among the words of a page that says one of the `heldWords`. It looks in the same
  /// way as the last look does, so it misses none that would stop a copy.
  public static func places(
    of held: Sought, on page: Page.ID, among words: [FoundWord]
  ) -> [Place] {
    // *front-door* is one word on the page and two to look for.
    let pieces = words.enumerated().flatMap { index, word in
      HeldText.words(of: word.text).map { (text: $0, word: index) }
    }
    let said = HeldText.Said(pieces.map(\.text))
    return held.texts.flatMap { held in
      held.places(among: said).map { range in
        let whole = Set(pieces[range].map(\.word)).sorted()
        return Place(page: page, areas: whole.map { words[$0].area }, text: held.original)
      }
    }
  }

  /// Words to look for, made ready once for all pages.
  public struct Sought: Sendable {
    let texts: [HeldText]
    public var isEmpty: Bool { texts.isEmpty }

    public init(_ words: [String]) { texts = words.map(HeldText.init) }
  }
}

/// The places where the words of one black area may be left, for each page.
struct LeftPlaces: Sendable {
  struct OnPage: Sendable {
    /// Where someone found them beforehand.
    var found: [[CGRect]] = []
    /// A name is also read in a signature, which nobody can say before it is drawn.
    var signatures: [CGRect] = []

    var isEmpty: Bool { found.isEmpty && signatures.isEmpty }
  }

  /// What the request says about all of its pages, for looking up. There can be hundreds of words to look for.
  struct Asked {
    /// By what they say, without what parts their letters.
    let places: [String: [LastLook.Place]]
    let black: [Page.ID: [CGRect]]
    /// The ones that no black touches.
    let signatures: [Page.ID: [CGRect]]

    init(_ request: LastLook.Request) {
      places = Dictionary(grouping: request.places.filter { !$0.areas.isEmpty }) { LeftPlaces.letters($0.text) }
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
  /// - Parameter isElsewhere: The black area isn't on what is copied: it was cut off, or is on a page that isn't in
  ///   this copy. Nobody can look there whether it lies on the words.
  init(_ held: HeldText, in asked: Asked, isElsewhere: Bool = false) {
    let wanted = ([held.original] + held.tellingParts).map(Self.letters)
    let black = asked.black
    var (isKnown, isHit) = (false, false)
    for text in Set(wanted) {
      let all = asked.places[text] ?? []
      let isCovered =
        isElsewhere
        || all.contains { place in
          place.areas.allSatisfy { Self.isUnder(black[place.page] ?? [], $0) }
        }
      isKnown = isKnown || !all.isEmpty
      isHit = isHit || isCovered
      guard isCovered else { continue }
      for place in all {
        let near = black[place.page] ?? []
        guard !place.areas.contains(where: { Self.touches(near, $0) }) else { continue }
        pages[place.page, default: OnPage()].found.append(place.areas)
      }
      // Nobody signs with a number.
      if !held.original.contains(where: \.isNumber) {
        for (page, signatures) in asked.signatures { pages[page, default: OnPage()].signatures = signatures }
      }
    }
    isMissed = isKnown && !isHit
  }

  var isEmpty: Bool { pages.isEmpty }
  func on(_ page: Page.ID) -> OnPage { pages[page] ?? OnPage() }

  private static func letters(_ text: String) -> String { HeldText.words(of: text).joined() }

  /// Covered for the most part, as the words were when the area got its text.
  private static func isUnder(_ black: [CGRect], _ area: CGRect) -> Bool {
    let covered = black.map { black in
      let part = black.intersection(area)
      return part.isNull ? 0 : part.width * part.height
    }.max()
    return covered.map { $0 > area.width * area.height * 0.4 } ?? false
  }

  private static func touches(_ black: [CGRect], _ area: CGRect) -> Bool {
    let words = area.insetBy(
      dx: min(room.across, area.width * 0.2), dy: area.height * room.up)
    return black.contains { $0.intersects(words) }
  }
}
