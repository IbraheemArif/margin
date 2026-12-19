import CoreGraphics
import Foundation
import PDFKit

/// One printed letter, in upright page space.
struct Letter {
  var character: Character
  /// As wide as the letter and as high as its line. Null for a space and for the second half of a ligature.
  var rect: CGRect
  /// Only the ink.
  var ink: CGRect?
  /// Where its foot is, if the kind of letter makes that clear.
  var baseline: CGFloat?
}

/// Finds where each letter of a page stands.
///
/// PDFKit answers this in two ways and neither is enough. Selections follow the text exactly, but where
/// words at slightly different heights overlap, such as a small label below the next line, they report one
/// tall box around both. The bounds of single characters are exact, but are numbered differently from the
/// text, and on turned pages they come back turned and out of place. Together they make up for each other.
struct LetterReader {
  private let page: PDFPage
  private let space: PageSpace
  private let toUpright: CGAffineTransform?
  private let count: Int

  static func read(_ page: PDFPage, in space: PageSpace, watch: Watch) throws -> [Letter] {
    guard page.numberOfCharacters <= Limits.characters else { throw FormReadingError.tooComplex }
    guard let string = page.string as NSString?, string.length > 0, string.length <= Limits.characters * 2 else {
      return []
    }
    return try LetterReader(page, in: space, string: string).letters(of: string, watch: watch)
  }

  private init(_ page: PDFPage, in space: PageSpace, string: NSString) {
    self.page = page
    self.space = space
    count = page.numberOfCharacters

    // Both ways a turned page has been seen to report its characters, tried on the first few letters.
    var ways = [space.fromPage]
    for origin in [.zero, page.bounds(for: .mediaBox).origin, page.bounds(for: .cropBox).origin] {
      let turnedBack = CGAffineTransform(rotationAngle: CGFloat(page.rotation) * .pi / 180)
      ways.append(
        turnedBack.concatenating(CGAffineTransform(translationX: origin.x, y: origin.y)).concatenating(space.fromPage))
    }
    var samples: [(glyph: Int, rect: CGRect)] = []
    var glyph = 0
    for index in 0..<min(string.length, 200) where samples.count < 24 {
      let character = string.character(at: index)
      if character == 10 || character == 13 { continue }
      if character != 32, glyph < page.numberOfCharacters,
        let rect = Self.selected(NSRange(location: index, length: 1), page)
      {
        samples.append((glyph, rect.applying(space.fromPage)))
      }
      glyph += 1
    }
    let scores = ways.map { way in
      samples.filter { Self.agree(page.characterBounds(at: $0.glyph).applying(way), $0.rect) }.count
    }
    let best = scores.indices.max { scores[$0] < scores[$1] || scores[$0] == scores[$1] && $0 > $1 }
    toUpright = best.flatMap { scores[$0] * 2 >= samples.count && !samples.isEmpty ? ways[$0] : nil }
  }

  private static func selected(_ range: NSRange, _ page: PDFPage) -> CGRect? {
    guard let rect = page.selection(for: range)?.bounds(for: page), !rect.isNull, !rect.isInfinite, rect.width > 0,
      rect.height > 0
    else { return nil }
    return rect
  }

  /// Whether the ink of a letter lies where a selection says the letter is.
  private static func agree(_ ink: CGRect, _ rect: CGRect) -> Bool {
    guard !ink.isNull, !ink.isInfinite, ink.width > 0, ink.height > 0 else { return false }
    let near = rect.insetBy(dx: -1.5, dy: -rect.height * 0.3)
    return near.contains(ink.middle)
  }

  private func letters(of string: NSString, watch: Watch) throws -> [Letter] {
    var letters: [Letter] = []
    var index = 0
    var glyph = 0
    var last = CGRect.null
    while index < string.length {
      if index.isMultiple(of: 512) { try watch.check() }
      let range = string.rangeOfComposedCharacterSequence(at: index)
      index = max(range.upperBound, index + 1)
      guard let character = string.substring(with: range).first else { continue }
      if character.isNewline || character.isWhitespace {
        letters.append(Letter(character: " ", rect: .null))
        if !character.isNewline { glyph += 1 }
        last = .null
        continue
      }
      guard let found = Self.selected(range, page) else { continue }
      let rect = found.applying(space.fromPage)
      // Both letters of a ligature are one character on the page and report the same place.
      if rect == last {
        letters.append(Letter(character: character, rect: .null))
        continue
      }
      last = rect
      let ink = ink(of: &glyph, at: rect)
      glyph += 1
      // A letter larger than the page says nothing anyone can read.
      guard rect.intersects(space.bounds), rect.width < space.size.width, rect.height < space.size.height else {
        continue
      }
      let before = letters.last.flatMap { $0.rect.isNull ? nil : $0 }
      letters.append(Self.letter(character, rect, ink, after: before))
    }
    Self.narrow(&letters)
    return letters
  }

  /// Where two columns meet, the last letter of one or the first of the other is given all the space in
  /// between, or each of them half of it. This gives it back.
  private static func narrow(_ letters: inout [Letter]) {
    /// Where the letter before ended, if it was too wide as well.
    var wideEnd: CGFloat?
    for index in letters.indices {
      let rect = letters[index].rect
      guard !rect.isNull, rect.width > rect.height * 1.25, rect.width > 12 else {
        wideEnd = nil
        continue
      }
      let isSecondHalf = wideEnd.map { abs($0 - rect.minX) < rect.height * 0.2 } == true
      wideEnd = rect.maxX
      if isSecondHalf {
        let next = index + 1 < letters.count ? letters[index + 1] : nil
        let width = next?.character == letters[index].character ? next?.rect.width ?? 0 : rect.height * 0.65
        letters[index].rect = CGRect(x: rect.maxX - width, y: rect.minY, width: width, height: rect.height)
        letters[index].ink = letters[index].ink.map {
          CGRect(x: $0.maxX - width, y: $0.minY, width: width, height: $0.height)
        }
      } else if index > 0, !letters[index - 1].rect.isNull,
        abs(letters[index - 1].rect.maxX - rect.minX) < rect.height * 0.2
      {
        letters[index].rect.size.width = min(rect.width, letters[index - 1].rect.width)
      } else if index + 1 < letters.count, !letters[index + 1].rect.isNull,
        abs(letters[index + 1].rect.minX - rect.maxX) < rect.height * 0.2,
        letters[index + 1].character == letters[index].character
      {
        let next = letters[index + 1]
        letters[index].rect = next.rect.offsetBy(dx: -next.rect.width, dy: 0)
        letters[index].ink = next.ink.map { $0.offsetBy(dx: -next.rect.width, dy: 0) }
        letters[index].baseline = next.baseline
      }
    }
  }

  /// The ink of the next character. The numbering slips now and then, so its neighbours get a try too.
  private func ink(of glyph: inout Int, at rect: CGRect) -> CGRect? {
    guard let toUpright else { return nil }
    // Where two cells of a table overlap, whole words change places.
    let steps = [0, 1, -1, 2, -2, 3] + (4...24).flatMap { [$0, -$0] }
    for step in steps where glyph + step >= 0 && glyph + step < count {
      let ink = page.characterBounds(at: glyph + step).applying(toUpright)
      if Self.agree(ink, rect) {
        glyph += step
        return ink
      }
    }
    return nil
  }

  // MARK: - Sizes

  private static func letter(_ character: Character, _ selected: CGRect, _ ink: CGRect?, after last: Letter?) -> Letter
  {
    var letter = Letter(character: character, rect: selected, ink: ink)
    guard let ink else { return letter }
    var size = size(of: character, ink)
    if let size { letter.baseline = baseline(of: character, ink, size: size) }
    let isShared =
      size.map { selected.height > $0 * 1.65 } ?? (last.map { $0.rect.height < selected.height * 0.7 } ?? false)
    guard isShared else {
      return letter
    }
    if let last, !last.rect.isNull, last.baseline != nil, size == nil { size = last.rect.height / 1.12 }
    let height = (size ?? ink.height * 1.4) * 1.12
    let foot = letter.baseline ?? last?.baseline ?? ink.minY
    letter.rect = CGRect(x: ink.minX, y: foot - height * 0.22, width: ink.width, height: height)
    return letter
  }

  /// About how large the type is, going by how high letters of this kind usually are.
  private static func size(of character: Character, _ ink: CGRect) -> CGFloat? {
    if character.isNumber || character.isUppercase && character.isASCII { return ink.height / 0.72 }
    if "bdfhkl".contains(character) { return ink.height / 0.74 }
    if "acemnorsuvwxz".contains(character) { return ink.height / 0.53 }
    if "gpqy".contains(character) { return ink.height / 0.73 }
    if character == "_" { return ink.width / 0.52 }
    if character == "." { return ink.height / 0.11 }
    return nil
  }

  private static func baseline(of character: Character, _ ink: CGRect, size: CGFloat) -> CGFloat? {
    if "gpqy".contains(character) { return ink.minY + size * 0.21 }
    if character == "_" { return ink.maxY + size * 0.08 }
    return character == "Q" ? nil : ink.minY
  }
}
