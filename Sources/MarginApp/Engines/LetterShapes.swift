import CoreGraphics
import CoreText
import Foundation
import PDFKit

/// How far the letters of a page reach. Of a word PDFKit says how high the file calls its line, and of a letter where its
/// shape lies: with the ring of an *Å*, the end of a slanted *f* and the tail of a *y*. Where one letter ends and the next
/// begins it only says the middle between them.
///
/// To find out about one letter takes PDFKit two milliseconds for each page, and all others are free then. A selection of a
/// letter takes about as long as that of a word, so it is only asked for where the box of the word can't say the same.
struct LetterShapes {
  /// How PDFKit counts the letters and lays them. It leaves out the breaks between lines, now and then something else, and
  /// says of a line that runs up the page where its letters would be if it lay flat.
  struct Way: Equatable {
    var shift = 0
    var turn = 0
  }
  private static let shifts = [0, -1, 1, -2, 2, -3, 3]

  private let page: PDFPage
  private let text: NSString
  private let breaks: [Int]
  private var way = Way()
  /// The letters of words that stand at an angle.
  private var slanted = IndexSet()
  private let jumps: LineJumps

  /// - Parameter words: All words of the page with their boxes, in the order of the text. Those with the same number stand on
  ///   one line.
  init(_ page: PDFPage, saying text: NSString, _ words: [(letters: NSRange, box: CGRect, line: Int)]) {
    (self.page, self.text) = (page, text)
    breaks = (0..<text.length).filter { [10, 13].contains(text.character(at: $0)) }
    jumps = LineJumps((0..<max(page.numberOfCharacters, 0)).map(page.characterBounds(at:)))
    slanted = slanted(words)
  }

  /// PDFKit says of letters at an angle where they would be if their line lay flat. By how much that is wrong depends on
  /// where they stand on the page, and with an angle of one degree it still looks as if it could be right. But on a line
  /// that lies flat every word and every letter is said to be equally high and to stand equally high, to a hair.
  private func slanted(_ words: [(letters: NSRange, box: CGRect, line: Int)]) -> IndexSet {
    func areLevel(_ one: CGRect, _ other: CGRect) -> Bool {
      let room = min(one.width, one.height, other.width, other.height) * 0.002
      return abs(one.minY - other.minY) < room && abs(one.maxY - other.maxY) < room
        || abs(one.minX - other.minX) < room && abs(one.maxX - other.maxX) < room
    }
    var slanted = IndexSet()
    var start = 0
    while start < words.count {
      let line = words[start...].prefix { $0.line == words[start].line }
      start = line.endIndex
      if line.count > 1, line.allSatisfy({ areLevel($0.box, line[line.startIndex].box) }) { continue }
      // Two columns can have the same number, so each word speaks for itself, and one letter goes by the others.
      let long = line.filter { $0.letters.length > 1 }
      let leaning = long.filter { word in
        guard let first = cell(of: word.letters.location, Way()),
          let last = cell(of: word.letters.upperBound - 1, Way())
        else { return true }
        return !areLevel(first, last)
      }
      let short = leaning.count * 2 > long.count ? line.filter { $0.letters.length == 1 } : []
      for word in leaning + short { slanted.insert(integersIn: word.letters.location..<word.letters.upperBound) }
    }
    return slanted
  }

  /// What can be said about a word by its letters.
  struct Measured {
    /// Where it stands, as high as PDFKit says.
    var box: CGRect
    /// How far its letters reach. Nil if nobody can say it: for letters at an angle, or if PDFKit says something that can't
    /// be.
    var letters: CGRect?
    /// About how large its letters are, from the smallest to the largest one.
    var sizes: ClosedRange<CGFloat>?
    /// A line begins with it that PDFKit has added to the one above.
    var isAfterJump = false
    /// How its letters are counted. Whoever asks about them again has to know that.
    fileprivate(set) var way: Way?
  }

  /// - Parameter box: Where PDFKit says that the word stands.
  mutating func measure(_ word: NSRange, in box: CGRect) -> Measured {
    var measured = Measured(box: box)
    guard let way = isEven(word, in: box) ? way : way(of: word) else { return measured }
    self.way = way
    measured.way = way
    var flat = Self.turned(box, 4 - way.turn)
    let isMisplaced = (word.location..<word.upperBound).contains { jumps.places[place(of: $0, way)] != nil }
    if isMisplaced {
      measured.isAfterJump = jumps.starts.contains(place(of: word.location, way))
      let ink = shapes(of: word, way).reduce(CGRect.null) { $0.union($1.1) }
      guard !ink.isNull else { return measured }
      flat = CGRect(x: ink.minX, y: flat.minY, width: ink.width, height: flat.height)
      measured.box = Self.turned(flat, way.turn)
    }
    let room = min(flat.width, flat.height)
    let near = flat.insetBy(dx: -room, dy: -room)
    let shapes = (word.location..<word.upperBound).compactMap { index -> CGRect? in
      guard let shape = flatShape(of: index, way), near.contains(shape) else { return nil }
      if let size = Self.size(of: text.character(at: index), as: shape) {
        measured.sizes =
          min(measured.sizes?.lowerBound ?? size, size)...max(measured.sizes?.upperBound ?? size, size)
      }
      return shape
    }
    guard let first = shapes.first, let last = shapes.last else { return measured }
    var reach = shapes.reduce(CGRect.null) { $0.union($1) }
    // Where the letters after a jump end is known exactly, and what PDFKit says of the room they have isn't.
    if !isMisplaced {
      // From right to left the last letter isn't the one at the right end.
      let end = first.minX <= last.minX ? flat : cell(of: word.upperBound - 1, way)
      reach.size.width =
        max(reach.maxX, last.maxX + swing(behind: word.upperBound - 1, last, in: end, way)) - reach.minX
      if isUnderAnother(word.location, first, way) || isUnderAnother(word.upperBound - 1, last, way) {
        reach = reach.insetBy(dx: -flat.height * 0.15, dy: 0)
      }
    }
    measured.letters = Self.turned(reach, way.turn)
    return measured
  }

  /// Whether the swing of the next letter goes over this one, as in handwriting. Then it can go beyond the word, and nobody
  /// says how far.
  private func isUnderAnother(_ letter: Int, _ shape: CGRect, _ way: Way) -> Bool {
    // A wide one is under none.
    guard shape.width < shape.height * 0.7, let cell = cell(of: letter, way) else { return false }
    return shape.width < cell.width * 0.55
  }

  /// How far the last letter of a word reaches into the space behind it, such as a slanted *f*, beyond what PDFKit says. It
  /// says the middle between its end and where the space begins, if the font has a space without any shape.
  ///
  /// - Parameter cell: Ends where the room of the letter ends.
  private func swing(behind letter: Int, _ shape: CGRect, in cell: CGRect?, _ way: Way) -> CGFloat {
    let next = letter + 1
    guard let cell, next < text.length, text.character(at: next) == 32,
      page.characterBounds(at: place(of: next, way)).height == 0
    else { return 0 }
    return min(max(shape.maxX - cell.maxX, 0), shape.height)
  }

  /// The room that a letter has on its flat line, as high as that.
  private func cell(of letter: Int, _ way: Way) -> CGRect? {
    page.selection(for: NSRange(location: letter, length: 1))?.bounds(for: page).nonEmpty.map {
      Self.turned($0, 4 - way.turn)
    }
  }

  /// Whether the letters lie the way they did in the last word: the first one begins where the word does, and the last one
  /// ends there. If they were counted wrongly, one of the two would be the next letter or a space. Nearly every word is.
  private func isEven(_ word: NSRange, in box: CGRect) -> Bool {
    guard !slanted.contains(word.location), let first = asSaid(word.location, way),
      let last = asSaid(word.upperBound - 1, way)
    else {
      return false
    }
    let flat = Self.turned(box, 4 - way.turn)
    // Some fonts have lines that are several times as high as their letters.
    let room = min(flat.height * 0.1, min(first.height, last.height) * 0.2)
    return abs(first.minX - flat.minX) < room && abs(last.maxX - flat.maxX) < room
      && flat.minY < first.midY && first.midY < flat.maxY && flat.minY < last.midY && last.midY < flat.maxY
  }

  /// The one of the last word, or else the one with which a letter lies where it stands. Of a letter with a long swing,
  /// such as a *J*, nobody can say that, so there are three to ask.
  private func way(of word: NSRange) -> Way? {
    guard !slanted.contains(word.location) else { return nil }
    let letters = [word.location, word.upperBound - 1, (word.location + word.upperBound) / 2]
    if letters.contains(where: { fits(way, $0) }) { return way }
    for letter in Set(letters).sorted() {
      for turn in 0..<4 {
        for shift in Self.shifts {
          let other = Way(shift: way.shift + shift, turn: turn)
          if fits(other, letter) { return other }
        }
      }
    }
    return nil
  }

  private func fits(_ way: Way, _ letter: Int) -> Bool {
    // Both as PDFKit says it, wrong or not.
    guard let place = page.selection(for: NSRange(location: letter, length: 1))?.bounds(for: page), !place.isEmpty,
      let shape = asSaid(letter, way).map({ Self.turned($0, way.turn) })
    else { return false }
    return abs(shape.midX - place.midX) < place.width * 0.6 + 0.2 && abs(shape.midY - place.midY) < place.height * 0.6
  }

  /// How PDFKit counts it.
  private func place(of letter: Int, _ way: Way) -> Int {
    letter - breaks.partitioningIndex { $0 >= letter } + way.shift
  }

  /// Where it would be if its line lay flat.
  private func flatShape(of letter: Int, _ way: Way) -> CGRect? {
    if let place = jumps.places[place(of: letter, way)] { return place.isEmpty ? nil : place }
    return asSaid(letter, way)
  }

  private func asSaid(_ letter: Int, _ way: Way) -> CGRect? {
    let place = place(of: letter, way)
    guard (0..<text.length).contains(place) else { return nil }
    let shape = page.characterBounds(at: place)
    let isPossible = [shape.minX, shape.minY, shape.maxX, shape.maxY].allSatisfy(\.isFinite) && !shape.isEmpty
    return isPossible ? shape : nil
  }

  /// Turned to the left by quarters, about the corner of the page.
  private static func turned(_ area: CGRect, _ quarters: Int) -> CGRect {
    switch quarters % 4 {
    case 1: CGRect(x: -area.maxY, y: area.minX, width: area.height, height: area.width)
    case 2: CGRect(x: -area.maxX, y: -area.maxY, width: area.width, height: area.height)
    case 3: CGRect(x: area.minY, y: -area.maxX, width: area.height, height: area.width)
    default: area
    }
  }
}

// MARK: - As high as a word itself

extension LetterShapes {
  /// How far a line of some font reaches below and above the feet of its letters, for letters of one point.
  struct Rise {
    let low: CGFloat
    let high: CGFloat
    static let usual = Rise(low: -0.235, high: 0.765)
  }

  /// Where the letters of a line stand, for telling how high its font is.
  func rise(of word: NSRange, in box: CGRect, size: CGFloat) -> Rise? {
    guard let way = way(of: word), let foot = foot(of: word, way) else { return nil }
    let flat = Self.turned(box, 4 - way.turn)
    return Rise(low: (flat.minY - foot) / size, high: (flat.maxY - foot) / size)
  }

  /// Some letters of one size, as high as their font.
  struct Own {
    let letters: NSRange
    let size: CGFloat
    let area: CGRect
    /// How far they reach.
    let ink: CGRect
  }

  /// Where some letters stand by themselves. PDFKit says of every word that it is as high as its line, and a line is as high
  /// as the heading or the large first letter on it, or as a cell in the middle beside two others. Nil if nobody can say it.
  ///
  /// - Parameters:
  ///   - isPart: They are only a part of a word, which has others of another size.
  ///   - joined: On lines that touch each other, where the word stands that they belong to, and how its letters are counted.
  func own(
    _ letters: NSRange, size: CGFloat, _ rise: Rise, font: String, isPart: Bool, joined: (box: CGRect, way: Way?)? = nil
  ) -> Own? {
    guard let way = joined.map(\.way) ?? way(of: letters) else { return nil }
    // Everywhere else a word that can't say it stays as high as PDFKit says. Selecting and finding go by that too.
    let said = joined == nil ? foot(of: letters, way) : nil
    guard let foot = said ?? (joined != nil || isPart ? foot(of: letters, way, size: size) : nil) else { return nil }
    var shapes = shapes(of: letters, way)
    if let joined {
      // A letter with an accent can count for two, and then the last one is the first of the next line.
      let near = Self.turned(joined.box, 4 - way.turn).insetBy(dx: -size, dy: -size)
      shapes = shapes.filter { near.intersects($0.1) }
    } else if shapes.dropFirst().dropLast().contains(where: { $0.1.width >= size * 1.5 }) {
      return nil
    }
    var ink = shapes.reduce(CGRect.null) { $0.union($1.1) }
    // If something else stands on the line behind a gap, PDFKit parts the gap between the letters on its two sides. The font
    // may be another one than that of the file, so there is some room for a wider letter.
    if let first = shapes.first, let last = shapes.last {
      func most(_ letter: Character) -> CGFloat { max(Self.width(of: letter, font, size) * 1.3, size * 0.7) }
      let end = letters.upperBound - 1
      let left = first.1.width > size ? max(first.1.maxX - most(first.0), ink.minX) : ink.minX
      let right =
        last.1.width > size
        ? min(last.1.minX + most(last.0), ink.maxX)
        : max(last.1.maxX + swing(behind: end, last.1, in: cell(of: end, way), way), ink.maxX)
      if left < right { ink = CGRect(x: left, y: ink.minY, width: right - left, height: ink.height) }
    }
    let area = CGRect(
      x: ink.minX, y: foot + rise.low * size, width: ink.width, height: (rise.high - rise.low) * size)
    return Own(
      letters: letters, size: size, area: Self.turned(area, way.turn), ink: Self.turned(ink, way.turn))
  }

  /// About how large a letter is, by how high it stands on its line. Nil for one that says little about it.
  private static func size(of letter: unichar, as shape: CGRect) -> CGFloat? {
    switch letter {
    // *A* to *Z* without those that some fonts let hang, the digits, and *b*, *d*, *h*, *k*, *l*.
    case 0x41...0x49, 0x4B...0x50, 0x52...0x5A, 0x30...0x39, 0x62, 0x64, 0x68, 0x6B, 0x6C: shape.height / 0.72
    // *a*, *c*, *e*, *m* to *o*, *r*, *s*, *u* to *x* and *z*.
    case 0x61, 0x63, 0x65, 0x6D...0x6F, 0x72, 0x73, 0x75...0x78, 0x7A: shape.height / 0.52
    default: nil
    }
  }

  /// Whether no part of a letter hangs below its line, in any usual font. In some *3*, *4*, *5*, *7* and *9* do.
  private static func standsOnLine(_ letter: unichar) -> Bool {
    switch letter {
    case 0x41...0x49, 0x4B...0x50, 0x52...0x5A, 0x30...0x32, 0x36, 0x38: true
    case 0x61...0x65, 0x68, 0x69, 0x6B...0x6F, 0x72...0x78, 0x7A: true
    default: false
    }
  }

  private static func width(of letter: Character, _ font: String, _ size: CGFloat) -> CGFloat {
    let font = CTFontCreateWithName(font as CFString, size, nil)
    var (letters, glyphs, advance) = (Array(String(letter).utf16), [CGGlyph](repeating: 0, count: 2), CGSize.zero)
    CTFontGetGlyphsForCharacters(font, &letters, &glyphs, letters.count)
    CTFontGetAdvancesForGlyphs(font, .horizontal, &glyphs, &advance, 1)
    return advance.width
  }

  /// The line that the letters stand on, wherever that is said to be. Nil if none of them stands on it.
  private func foot(of word: NSRange, _ way: Way) -> CGFloat? {
    let feet = (word.location..<word.upperBound).compactMap { index -> CGFloat? in
      guard let shape = flatShape(of: index, way), Self.size(of: text.character(at: index), as: shape) != nil else {
        return nil
      }
      return shape.minY
    }.sorted()
    return feet.isEmpty ? nil : feet[feet.count / 2]
  }

  /// The same where lines touch each other. How high they stand is all that is known for sure there, so it is asked more
  /// strictly, and a word that can't say it goes by those beside it. Nil if nobody can say it.
  private func foot(of word: NSRange, _ way: Way, size: CGFloat) -> CGFloat? {
    func foot(_ index: Int, isOwn: Bool = false) -> CGFloat? {
      let letter = text.character(at: index)
      guard Self.standsOnLine(letter), let shape = flatShape(of: index, way) else { return nil }
      // Beside a heading small print can stand higher than it.
      guard isOwn || Self.size(of: letter, as: shape).map({ abs($0 - size) < size * 0.25 }) == true else { return nil }
      return shape.minY
    }
    let feet = (word.location..<word.upperBound).compactMap { foot($0, isOwn: true) }.sorted()
    if !feet.isEmpty { return feet[feet.count / 2] }
    // *gyp* and a dash don't say it, but what stands beside them on their line does.
    func isLineEnd(_ index: Int) -> Bool { [10, 13].contains(text.character(at: index)) }
    for index in (max(word.location - 40, 0)..<word.location).reversed() {
      if isLineEnd(index) || jumps.starts.contains(place(of: index + 1, way)) { break }
      if let foot = foot(index) { return foot }
    }
    for index in word.upperBound..<max(min(word.upperBound + 40, text.length), word.upperBound) {
      if isLineEnd(index) || jumps.starts.contains(place(of: index, way)) { break }
      if let foot = foot(index) { return foot }
    }
    // In most fonts a tail is as long as this.
    return shapes(of: word, way).filter { "gjpqy".contains($0.0) }.map { $0.1.minY + size * 0.21 }.min()
  }

  /// The letters with the flat shape of each, up to where another line begins.
  private func shapes(of word: NSRange, _ way: Way) -> [(Character, CGRect)] {
    let range = word.location..<word.upperBound
    let next = range.dropFirst().first { jumps.starts.contains(place(of: $0, way)) } ?? word.upperBound
    return (word.location..<next).compactMap { index in
      guard let scalar = Unicode.Scalar(text.character(at: index)), let shape = flatShape(of: index, way) else {
        return nil
      }
      return (Character(scalar), shape)
    }
  }
}

extension CGRect {
  fileprivate var nonEmpty: CGRect? { isEmpty ? nil : self }
}
