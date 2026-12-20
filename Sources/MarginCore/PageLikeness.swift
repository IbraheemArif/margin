import CoreGraphics
import CryptoKit
import Foundation

/// What a page says, or how it looks if it says nothing, in so few bytes that it can be kept with the work.
///
/// Another version of a PDF has other bytes and other page numbers. Two pages with the same likeness say the
/// same on paper of the same size, so it is known again where the page went. A page that was changed has
/// another one, and nothing can be said about it.
public struct PageLikeness: Hashable, Sendable {
  private let digest: Data

  /// Of the page as it was opened, without what was done to it. It reads the page, so it doesn't belong on the
  /// main thread. Nil if the page can't be read.
  public init?(_ page: Page) {
    var sheet = page.sheet
    sheet.turn = .none
    let size = sheet.size
    var hasher = SHA256()
    hasher.update(data: Data("\(Int(size.width.rounded())) \(Int(size.height.rounded()))".utf8))
    let words = page.source.flatMap { file, index in file.withPage(index) { $0.string ?? "" } }
    // Where words and lines end is not the same in every version of macOS.
    let letters = (words ?? "").unicodeScalars.filter(CharacterSet.alphanumerics.contains)
    hasher.update(data: Data(String(String.UnicodeScalarView(letters)).utf8))
    // A scanner may write its own name on every page, and that says nothing about this one.
    if letters.count < Self.fewLetters {
      guard let picture = Self.picture(of: sheet, size, saysEnough: !letters.isEmpty) else { return nil }
      hasher.update(data: picture)
    }
    digest = Data(hasher.finalize().prefix(Self.byteCount))
  }

  private static let byteCount = 16
  private static let fewLetters = 100

  /// A scan or a drawing from across the room: sixteen squares along its longer side, in eight greys. Most of what is on
  /// paper is light, so the greys are too.
  ///
  /// An empty page looks like every other one, and so does a letter of one line. Nil for those, unless their words say
  /// enough.
  private static func picture(of sheet: Sheet, _ size: CGSize, saysEnough: Bool) -> Data? {
    let side = max(size.width, size.height)
    guard let drawn = Rendering(size: size, scale: 320 / side, drawing: { sheet.draw(in: $0) }) else { return nil }
    let squares = drawn.darkness(side: side / 16)
    guard saysEnough || squares.count(where: { $0 > 4 }) >= squares.count / 8 else { return nil }
    return Data(squares.map { UInt8(min($0 / 16, 7)) })
  }
}

extension PageLikeness: Codable {
  public init(from decoder: any Decoder) throws {
    digest = try decoder.singleValueContainer().decode(Data.self)
    guard digest.count == Self.byteCount else { throw Problem.savedWorkDamaged }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(digest)
  }
}

/// Which page of one version of a document is which page of another one.
struct PagePairs {
  /// For each page of the old version its number in the new one, or nil if it has no place there.
  private(set) var places: [Int?]
  /// The ones that say the same in both. The others are only where they would be if nothing was exchanged.
  private(set) var known: Set<Int> = []

  /// - Parameters:
  ///   - old: The likeness of each page of the old version, or nil where it isn't known.
  ///   - new: The same for the new one.
  init(_ old: [PageLikeness?], _ new: [PageLikeness?]) {
    places = Array(repeating: nil, count: old.count)
    var isFree = Array(repeating: true, count: new.count)
    func pair(_ page: Int, _ place: Int) {
      places[page] = place
      isFree[place] = false
    }

    // Those that are still in the same order, as many as there are.
    let kept = Self.inOrder(old, new)
    for (page, place) in kept {
      pair(page, place)
      known.insert(page)
    }
    // Those that were moved.
    for page in old.indices where places[page] == nil && old[page] != nil {
      guard let place = new.indices.first(where: { isFree[$0] && new[$0] == old[page] }) else { continue }
      pair(page, place)
      known.insert(page)
    }
    // Two pages that look the same can't be told apart, such as scans with nothing but the name of the scanner on them.
    // They keep the places they were given, and whoever held one of them back is told to look.
    func isOne(_ likeness: PageLikeness?, of all: [PageLikeness?]) -> Bool { all.count { $0 == likeness } == 1 }
    known = known.filter { isOne(old[$0], of: old) && isOne(old[$0], of: new) }
    // Between two pages that are known, the others are most likely still in their order.
    var (page, place) = (0, 0)
    for end in kept + [(old.count, new.count)] {
      while page < end.0, place < end.1 {
        if places[page] != nil { page += 1 } else if !isFree[place] { place += 1 } else { pair(page, place) }
      }
      (page, place) = (end.0 + 1, end.1 + 1)
    }
    // Whatever is left may be anywhere. A page that was held back must not come back as a new one as long as there
    // is any that nobody knows.
    for page in old.indices where places[page] == nil {
      guard let place = isFree.firstIndex(of: true) else { break }
      pair(page, place)
    }
  }

  /// The longest row of pages that comes in the same order in both.
  private static func inOrder(_ old: [PageLikeness?], _ new: [PageLikeness?]) -> [(Int, Int)] {
    var longest = Array(repeating: Array(repeating: 0, count: new.count + 1), count: old.count + 1)
    for page in old.indices.reversed() {
      for place in new.indices.reversed() {
        longest[page][place] =
          old[page] != nil && old[page] == new[place]
          ? longest[page + 1][place + 1] + 1 : max(longest[page + 1][place], longest[page][place + 1])
      }
    }
    var pairs: [(Int, Int)] = []
    var (page, place) = (0, 0)
    while page < old.count, place < new.count {
      if old[page] != nil, old[page] == new[place] {
        pairs.append((page, place))
        (page, place) = (page + 1, place + 1)
      } else if longest[page + 1][place] >= longest[page][place + 1] {
        page += 1
      } else {
        place += 1
      }
    }
    return pairs
  }
}
