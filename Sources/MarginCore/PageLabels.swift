import CoreGraphics
import CoreText
import Foundation

/// Page numbers and a watermark. Each is one thing that is kept with the work, and the words on every page are drawn
/// from it: so they follow when pages are added, moved or left out, and are changed or removed all at once.
///
/// They are never marks of their own. `Packet` gives each page that is sent `Page.number` and `Page.watermark`, which
/// the desk and every copy draw like the other marks, under all of them.
public struct PageLabels: Codable, Equatable, Sendable {
  public var numbers: PageNumbers?
  public var watermark: Watermark?

  public init(numbers: PageNumbers? = nil, watermark: Watermark? = nil) {
    self.numbers = numbers
    self.watermark = watermark
  }

  public var isEmpty: Bool { numbers == nil && watermark == nil }

  public enum Kind: Sendable { case numbers, watermark }

  /// Work that was kept can say anything.
  var isUsable: Bool { numbers?.isUsable != false && watermark?.isUsable != false }
}

/// Where the words stand on a page.
public struct LabelPlace: Codable, Equatable, Hashable, Sendable {
  public enum Edge: String, Codable, CaseIterable, Sendable { case top, middle, bottom }
  /// *Outside* and *inside* go by facing pages: the first page is a right-hand one, as in a book.
  public enum Side: String, Codable, CaseIterable, Sendable { case left, centre, right, outside, inside }

  public var edge: Edge
  public var side: Side
  /// From the edge of the paper to the words, in points, at the top or bottom and at the left or right.
  public var distance: CGFloat

  public init(edge: Edge, side: Side, distance: CGFloat = LabelPlace.usualDistance) {
    self.edge = edge
    self.side = side
    self.distance = distance
  }

  /// Half an inch, where Word and Google Docs put a footer.
  public static let usualDistance: CGFloat = 36
  public static let distances: ClosedRange<CGFloat> = 0...720

  /// The left or right of a page that is `position` among those that are counted, from 1.
  func horizontal(at position: Int) -> Side {
    let isRightHand = position % 2 == 1
    return switch side {
    case .outside: isRightHand ? .right : .left
    case .inside: isRightHand ? .left : .right
    default: side
    }
  }

  /// Where something of `size` goes on a page.
  func frame(of size: CGSize, on page: CGSize, at position: Int) -> CGRect {
    let edge = min(distance, max((page.width - size.width) / 2, 0))
    let x: CGFloat =
      switch horizontal(at: position) {
      case .left: edge
      case .right: page.width - edge - size.width
      default: (page.width - size.width) / 2
      }
    let rise = min(distance, max((page.height - size.height) / 2, 0))
    let y: CGFloat =
      switch self.edge {
      case .top: page.height - rise - size.height
      case .middle: (page.height - size.height) / 2
      case .bottom: rise
      }
    return CGRect(origin: CGPoint(x: x, y: y), size: size)
  }
}

/// Which pages have the words.
public struct LabelPages: Codable, Equatable, Hashable, Sendable {
  public enum Kind: String, Codable, CaseIterable, Sendable { case all, allButFirst, range, odd, even }

  public var kind: Kind
  /// The first and last page of a range, counted from 1 among those that count. Without `to` it goes to the end.
  public var from: Int
  public var to: Int?
  /// Pages that are left out of the copy count as well, so that the others keep their numbers.
  public var countsLeftOut: Bool

  public init(_ kind: Kind = .all, from: Int = 1, to: Int? = nil, countsLeftOut: Bool = false) {
    self.kind = kind
    self.from = from
    self.to = to
    self.countsLeftOut = countsLeftOut
  }

  /// Whether the page that is `position` of `count` has them.
  public func includes(_ position: Int, of count: Int) -> Bool {
    switch kind {
    case .all: true
    case .allButFirst: position > 1
    case .range: position >= from && position <= min(to ?? count, count)
    case .odd: position % 2 == 1
    case .even: position % 2 == 0
    }
  }

  var isUsable: Bool { Self.numbers.contains(from) && (to.map(Self.numbers.contains) ?? true) }
  static let numbers = -1_000_000...1_000_000
}

/// How the words look.
public struct LabelLook: Codable, Equatable, Hashable, Sendable {
  /// The PostScript name of a font on this Mac. Nil is the Mac's own font.
  public var font: String?
  /// Of the letters, in points. Nil makes a watermark as large as the page allows.
  public var size: CGFloat?
  /// Black, blue or rust, the colours of the toolbar.
  public var ink: Mark.Ink
  public var isBold: Bool
  /// White behind the words, so that they can be read on a scan.
  public var hasGround: Bool
  /// The font and size were taken from the small print of the document. Only the panel needs to know.
  public var matchesPage: Bool

  public init(
    font: String? = nil, size: CGFloat? = 10, ink: Mark.Ink = .black, isBold: Bool = false, hasGround: Bool = false,
    matchesPage: Bool = false
  ) {
    self.font = font
    self.size = size
    self.ink = ink
    self.isBold = isBold
    self.hasGround = hasGround
    self.matchesPage = matchesPage
  }

  var print: PrintLook { PrintLook(font: font, isBold: isBold) }

  var isUsable: Bool {
    (font?.utf8.count ?? 0) <= Limits.nameLength && (size.map(Limits.textSize.contains) ?? true)
  }
}

/// A number on each page, with words around it if somebody wants them.
public struct PageNumbers: Codable, Equatable, Sendable {
  /// How a number is written.
  public enum Numerals: String, Codable, CaseIterable, Sendable {
    /// 1 2 3
    case arabic
    /// i ii iii
    case romanLower
    /// I II III
    case romanUpper
    /// a b c, then aa bb cc, as in Word.
    case letters

    public func write(_ number: Int) -> String {
      switch self {
      case .arabic: String(number)
      case .romanLower: Self.roman(number)?.lowercased() ?? String(number)
      case .romanUpper: Self.roman(number) ?? String(number)
      case .letters:
        number < 1
          ? String(number)
          : String(repeating: String(UnicodeScalar(UInt8(97 + (number - 1) % 26))), count: (number - 1) / 26 + 1)
      }
    }

    private static func roman(_ number: Int) -> String? {
      guard (1...3999).contains(number) else { return nil }
      let values = [
        (1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"),
        (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I"),
      ]
      var (left, written) = (number, "")
      for (value, letters) in values {
        while left >= value {
          written += letters
          left -= value
        }
      }
      return written
    }
  }

  /// Stands for the number of the page in `words`.
  public static let number = "{n}"
  /// Stands for the number of the last page.
  public static let total = "{total}"

  /// What stands on a page, such as *Page {n} of {total}*.
  public var words: String
  public var numerals: Numerals
  /// The number of the first page that has one. Nil numbers each page by its place, as Word does when the first page
  /// has none.
  public var start: Int?
  public var place: LabelPlace
  public var pages: LabelPages
  public var look: LabelLook

  public init(
    words: String = PageNumbers.number, numerals: Numerals = .arabic, start: Int? = nil,
    place: LabelPlace = LabelPlace(edge: .bottom, side: .centre), pages: LabelPages = LabelPages(),
    look: LabelLook = LabelLook()
  ) {
    self.words = words
    self.numerals = numerals
    self.start = start
    self.place = place
    self.pages = pages
    self.look = look
  }

  /// Where the words would stand on a page of this size that is `position` of `count`, without a number of its own.
  public func frame(on page: CGSize, at position: Int, of count: Int) -> CGRect? {
    let key = PageLabels.Made.Key(size: page, position: position, number: position, total: count)
    return PageLabels.mark(self, key, on: Page.ID())?.frame
  }

  /// The words with the numbers in them.
  public func text(_ number: Int, of total: Int) -> String {
    words.replacingOccurrences(of: Self.total, with: numerals.write(total))
      .replacingOccurrences(of: Self.number, with: numerals.write(number))
  }

  /// What stands beside the numbers, the same on every page.
  public var wordsWithoutNumbers: String {
    words.replacingOccurrences(of: Self.total, with: "").replacingOccurrences(of: Self.number, with: "")
  }

  public var saysSomething: Bool { words.contains { !$0.isWhitespace } }

  var isUsable: Bool {
    words.utf8.count <= Limits.nameLength && (start.map(LabelPages.numbers.contains) ?? true) && pages.isUsable
      && look.isUsable && LabelPlace.distances.contains(place.distance)
  }
}

/// Pale words on each page, straight or from one corner towards the other.
public struct Watermark: Codable, Equatable, Sendable {
  public var words: String
  /// From the bottom left towards the top right, or straight.
  public var isAcross: Bool
  /// How much it shows, from 0 to 1. It must not hide what is under it.
  public var strength: CGFloat
  public var place: LabelPlace
  public var pages: LabelPages
  public var look: LabelLook

  public init(
    words: String, isAcross: Bool = true, strength: CGFloat = 0.12,
    place: LabelPlace = LabelPlace(edge: .middle, side: .centre), pages: LabelPages = LabelPages(),
    look: LabelLook = LabelLook(size: nil, isBold: true)
  ) {
    self.words = words
    self.isAcross = isAcross
    self.strength = strength
    self.place = place
    self.pages = pages
    self.look = look
  }

  public var saysSomething: Bool { words.contains { !$0.isWhitespace } }

  var isUsable: Bool {
    words.utf8.count <= Limits.nameLength && (0...1).contains(strength) && pages.isUsable && look.isUsable
      && LabelPlace.distances.contains(place.distance)
  }
}

// MARK: - On the pages

extension PageLabels {
  /// What is put on one page.
  struct OnPage: Equatable {
    var number: Mark?
    var watermark: Mark?
  }

  /// The words for each page that is sent.
  ///
  /// - Parameters:
  ///   - sent: In their order.
  ///   - all: Those and the pages that are left out, in their order. Deleted ones aren't among them.
  ///   - made: What was worked out before, for the same page and the same choices. Most changes are to one mark,
  ///     and setting the words of five hundred pages again for each would be slow.
  func onPages(_ sent: [Page], among all: [Page], made: inout [Page.ID: Made]) -> [Page.ID: OnPage] {
    var result: [Page.ID: OnPage] = [:]
    var kept: [Page.ID: Made] = [:]
    let numbering = numbers.map { Numbering($0.pages, sent: sent, all: all, start: $0.start) }
    let marking = watermark.map { Numbering($0.pages, sent: sent, all: all, start: nil) }
    for page in sent {
      var known = made[page.id] ?? Made()
      var here = OnPage()
      if let numbers, numbers.saysSomething, let place = numbering?.place(of: page.id) {
        let key = Made.Key(size: page.size, position: place.position, number: place.number, total: place.total)
        if known.number?.key != key || known.number?.numbers != numbers {
          known.number = (key, numbers, Self.mark(numbers, key, on: page.id))
        }
        here.number = known.number?.mark
      }
      if let watermark, watermark.saysSomething, let place = marking?.place(of: page.id) {
        let key = Made.Key(size: page.size, position: place.position, number: 0, total: 0)
        if known.watermark?.key != key || known.watermark?.watermark != watermark {
          known.watermark = (key, watermark, Self.mark(watermark, key, on: page.id))
        }
        here.watermark = known.watermark?.mark
      }
      kept[page.id] = known
      if here != OnPage() { result[page.id] = here }
    }
    made = kept
    return result
  }

  /// What was worked out for a page.
  struct Made: Sendable {
    struct Key: Equatable, Sendable {
      let size: CGSize
      let position: Int
      let number: Int
      let total: Int
    }

    var number: (key: Key, numbers: PageNumbers, mark: Mark?)?
    var watermark: (key: Key, watermark: Watermark, mark: Mark?)?
  }

  fileprivate static func mark(_ numbers: PageNumbers, _ key: Made.Key, on page: Page.ID) -> Mark? {
    let text = numbers.text(key.number, of: key.total)
    let size = numbers.look.size ?? 10
    guard Limits.textSize.contains(size), !text.isEmpty else { return nil }
    let look = numbers.look.print
    // Never wider than the paper: the words go on in the next line.
    let width = min(Lettering.width(of: text, size: size, look), max(key.size.width - 2 * numbers.place.distance, size))
    var note = TextNote(text, topLeft: .zero, width: width, size: size, look: look)
    note.alignment =
      switch numbers.place.horizontal(at: key.position) {
      case .left: .left
      case .right: .right
      default: .centre
      }
    note.ground = numbers.look.hasGround ? .white : nil
    var frame = numbers.place.frame(of: note.frame.size, on: key.size, at: key.position)
    // Measured to the letters, as in Word: the room a text keeps under its last line doesn't count.
    if numbers.place.edge == .bottom { frame.origin.y = max(frame.minY - 4, 0) }
    note.frame = frame
    return Mark(.text(note), ink: numbers.look.ink, id: id(of: page, salt: 1))
  }

  private static func mark(_ watermark: Watermark, _ key: Made.Key, on page: Page.ID) -> Mark? {
    let paper = key.size
    let area = CGRect(origin: .zero, size: paper).insetBy(dx: paper.width * 0.08, dy: paper.height * 0.08)
    let angle = watermark.isAcross ? atan2(area.height, area.width) : 0
    var stamp = Stamp(watermark.words, in: area, angle: angle, hasFrame: false, strength: watermark.strength)
    stamp.look = watermark.look.print
    // As large as asked, or as large as the paper allows.
    let size = stamp.box(ofSize: watermark.look.size)
    stamp.rect = watermark.place.frame(of: size, on: paper, at: key.position)
    return Mark(.stamp(stamp), ink: watermark.look.ink, id: id(of: page, salt: 2))
  }

  /// The same for each page each time, so that the window changes what it shows instead of showing something new.
  private static func id(of page: Page.ID, salt: UInt8) -> UUID {
    var bytes = page.uuid
    bytes.15 ^= salt
    bytes.14 ^= 0xA5
    return UUID(uuid: bytes)
  }
}

/// The places of the pages that count, and the numbers they get.
private struct Numbering {
  private var positions: [Page.ID: Int] = [:]
  private let pages: LabelPages
  private let count: Int
  /// What is added to a place to give its number.
  private let shift: Int

  init(_ pages: LabelPages, sent: [Page], all: [Page], start: Int?) {
    let counted = pages.countsLeftOut ? all : sent
    for (index, page) in counted.enumerated() { positions[page.id] = index + 1 }
    self.pages = pages
    count = counted.count
    let first = sent.lazy.compactMap { [positions] in positions[$0.id] }.first { pages.includes($0, of: counted.count) }
    shift = first.map { (start ?? $0) - $0 } ?? 0
  }

  func place(of page: Page.ID) -> (position: Int, number: Int, total: Int)? {
    guard let position = positions[page], pages.includes(position, of: count) else { return nil }
    return (position, position + shift, count + shift)
  }
}
