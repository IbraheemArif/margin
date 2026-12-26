import CoreGraphics
import Foundation
import PDFKit

/// Which letters of the text that a page was read from. Whoever finds words there and whoever selects them count the same
/// letters, so nobody has to look at the page for what is known already.
public struct SourceLetters: Equatable, Sendable {
  /// In UTF-16 units.
  public var range: Range<Int>
  /// What stands in the fields of a page is a text of its own.
  public var isInField: Bool

  public init(_ range: Range<Int>, isInField: Bool = false) { (self.range, self.isInField) = (range, isInField) }
}

/// The words printed on a page, letter by letter, for selecting and copying them.
///
/// Whoever asks it for words or their places says what is black on the page, because it doesn't change with the page:
/// `Page.blackAreas`. Nobody can leave that out by mistake. Who really means everything that is printed there, black or
/// not, writes `except: []`.
///
/// Whoever reads the page finds its words, their lines and their order. This adds where each letter
/// is, which lines belong together, and what is left out because it lies under a black area.
public struct PrintedText: Sendable {
  /// A word as it was found, with the line it stands on.
  public struct Word: Sendable {
    public var text: String
    /// On the page as it is seen.
    public var area: CGRect
    public var line: Int
    /// Nil if whoever read it doesn't say.
    public var source: SourceLetters?
    /// The PostScript name and the size of its font, if they are known. They say what a wide gap between two words is.
    public var font: String?
    public var size: CGFloat?

    public init(
      _ text: String, in area: CGRect, line: Int, source: SourceLetters? = nil, font: String? = nil,
      size: CGFloat? = nil
    ) {
      self.text = text
      self.area = area
      self.line = line
      self.source = source
      self.font = font
      self.size = size
    }
  }

  /// The same with its place in the whole text.
  private struct Placed {
    let letters: Range<Int>
    let area: CGRect
    let source: SourceLetters?
    /// The file has no space before it, although it stands apart.
    let goesOn: Bool
    /// How many spaces stand before it, if its line is written again.
    let spaces: Int
  }

  /// Lines under one another, such as a paragraph.
  private struct Block {
    let letters: Range<Int>
    /// On the page as it is seen.
    let area: CGRect
    let turn: QuarterTurn
    let places: LetterPlaces
  }

  /// All words, with one character between every two of them. Lines of the same paragraph are joined
  /// by a space, and all others by a line break.
  public let text: String
  private let blocks: [Block]
  private let words: [Placed]
  /// The letters of each text that belongs together, one after another, and whether its line begins with it. See
  /// `PrintedLine.pieces`.
  private let pieces: [(letters: Range<Int>, isFirst: Bool)]
  /// Spaces that the file doesn't have: after a hyphen at the end of a line, and between two texts that it has as one word.
  private let unwritten: Set<Int>

  public var count: Int { text.utf16.count }
  public var isEmpty: Bool { words.isEmpty }

  public init(_ words: [Word], on page: Page) {
    let letters = LettersOfPage(page)
    var lines: [PrintedLine] = []
    var from = words.startIndex
    while from < words.endIndex {
      let end = words[from...].firstIndex { $0.line != words[from].line } ?? words.endIndex
      let real = words[from..<end].filter { !$0.text.isEmpty && !$0.area.isEmpty && !$0.area.isInfinite }
      if let line = PrintedLine(real.flatMap(letters.parts)) { lines.append(line) }
      from = end
    }
    let groups = PrintedLine.paragraphs(lines)

    var text = ""
    var count = 0
    var blocks: [Block] = []
    var placed: [Placed] = []
    var pieces: [(Range<Int>, Bool)] = []
    let rules = RulesOfPage(page)
    var unwritten: Set<Int> = []
    for group in groups {
      let start = count
      var set: [LetterPlaces.Line] = []
      for (index, line) in group.enumerated() {
        let first = count
        let others = [index - 1, index + 1].filter(group.indices.contains).map { group[$0] }
        for piece in line.pieces(beside: others, isRuled: rules.parts) {
          let start = count
          for (index, spaces) in zip(piece, [1] + line.spaces(in: piece)) {
            let word = line.words[index]
            let letters = count..<count + word.text.utf16.count
            if line.goOn[index] { unwritten.insert(count - 1) }
            placed.append(
              Placed(
                letters: letters, area: word.area, source: word.source, goesOn: line.goOn[index], spaces: spaces))
            count = letters.upperBound + 1
          }
          pieces.append((start..<count - 1, start == first))
        }
        let next = index + 1 < group.count ? group[index + 1] : nil
        let end = next.map { line.end(before: $0, in: group) } ?? .hard
        if end == .hyphen { unwritten.insert(count - 1) }
        text += line.words.map(\.text).joined(separator: " ") + (end == .hard ? "\n" : " ")
        set.append(
          LetterPlaces.Line(letters: first..<count, area: line.area, offsets: line.offsets))
      }
      let turn = group[0].turn
      blocks.append(
        Block(
          letters: start..<count,
          area: group.reduce(CGRect.null) { $0.union($1.area) }.applying(turn.aboutOrigin),
          turn: turn,
          // Counted to the end of the block, so that the last line has a place after its last letter.
          places: LetterPlaces(set, count: count, placing: turn.aboutOrigin)))
    }
    // Nothing comes after the last word.
    if !text.isEmpty { text.removeLast() }
    self.text = text
    self.blocks = blocks
    self.words = placed
    self.pieces = pieces
    self.unwritten = unwritten
  }

  // MARK: Places

  /// The place between two letters that is nearest to a point on the page.
  public func index(at point: CGPoint) -> Int {
    // First the paragraph. Otherwise a line in the next column would be as near as one further down.
    let nearest = blocks.min { $0.area.distance(to: point) < $1.area.distance(to: point) }
    return min(nearest?.places.index(at: point) ?? 0, count)
  }

  /// The word at a point, or the nearest one if it is that near.
  private func word(at point: CGPoint, within distance: CGFloat) -> Int? {
    let nearest = words.indices.min {
      words[$0].area.distance(to: point) < words[$1].area.distance(to: point)
    }
    return nearest.flatMap { words[$0].area.distance(to: point) <= distance ? $0 : nil }
  }

  /// The same, unless it lies under black.
  public func word(at point: CGPoint, within distance: CGFloat, except black: [CGRect])
    -> Range<Int>?
  {
    word(at: point, within: distance).flatMap {
      Self.isCovered(words[$0].area, by: black) ? nil : words[$0].letters
    }
  }

  /// The caret before a letter, without a width of its own.
  public func caret(before index: Int) -> CGRect {
    block(of: index)?.places.caret(before: index) ?? .null
  }

  private func block(of index: Int) -> Block? {
    blocks.first { $0.letters.contains(index) } ?? blocks.last
  }

  private func turn(at index: Int) -> QuarterTurn { block(of: index)?.turn ?? .none }

  /// What some letters cover, one area for each line, or more if a part of it is under black.
  public func areas(of letters: Range<Int>, except black: [CGRect]) -> [CGRect] {
    visible(letters, except: black).flatMap { part in
      blocks.filter { $0.letters.overlaps(part) }.flatMap { $0.places.areas(of: part) }
    }.filter { $0.width > 0.1 && $0.height > 0.1 }
  }

  /// The places of the words that some letters are in, one for each line, and each as high as its words. Those of a line can
  /// be much higher, if there is a heading on it as well.
  public func wordAreas(of letters: Range<Int>, except black: [CGRect]) -> [CGRect] {
    visible(letters, except: black).flatMap { part in
      let words = words.filter { $0.letters.overlaps(part) }
      return lines(touching: part).compactMap { line in
        let area = words.filter { $0.letters.overlaps(line) }.reduce(CGRect.null) { $0.union($1.area) }
        return area.isNull ? nil : area
      }
    }
  }

  // MARK: Words and lines

  /// All of the words that some letters are in.
  public func wholeWords(around letters: Range<Int>) -> Range<Int> {
    func isTouched(_ word: Placed) -> Bool {
      word.letters.overlaps(letters) || letters.isEmpty && word.letters.contains(letters.lowerBound)
    }
    guard var first = words.firstIndex(where: isTouched), var last = words.lastIndex(where: isTouched) else {
      return letters
    }
    // What is one word in the file is covered and marked as one.
    while words[first].goesOn { first -= 1 }
    while last + 1 < words.count, words[last + 1].goesOn { last += 1 }
    return words[first].letters.lowerBound..<words[last].letters.upperBound
  }

  /// The letters that were found in the text the page was read from. Nil if none of their words is here.
  ///
  /// The place on the page can't say that: paragraphs reach into each other, letters such as *fi* are drawn as one, and on a
  /// scan only whole words have a place.
  public func letters(of found: SourceLetters) -> Range<Int>? {
    let parts = words.compactMap { word -> Range<Int>? in
      guard let source = word.source, source.isInField == found.isInField, source.range.overlaps(found.range)
      else { return nil }
      let part = source.range.clamped(to: found.range)
      let start = word.letters.lowerBound - source.range.lowerBound
      return part.lowerBound + start..<part.upperBound + start
    }
    guard let first = parts.first, let last = parts.last else { return nil }
    return first.lowerBound..<last.upperBound
  }

  /// What a double click at a place means: the word there without its punctuation, or the
  /// punctuation.
  public func word(around index: Int) -> Range<Int> {
    let all = text as NSString
    guard all.length > 0 else { return 0..<0 }
    // At the end of a word, the word is meant and not the space after it.
    let isAfter = index >= all.length || index > 0 && Self.isSpace(all.character(at: index))
    let index = min(max(isAfter ? index - 1 : index, 0), all.length - 1)
    let line = line(around: index)
    var found = all.rangeOfComposedCharacterSequence(at: index)
    all.enumerateSubstrings(
      in: NSRange(line), options: [.byWords, .substringNotRequired]
    ) { _, range, _, stop in
      guard NSLocationInRange(index, range) else { return }
      found = range
      stop.pointee = true
    }
    return found.location..<found.upperBound
  }

  private static func isSpace(_ letter: unichar) -> Bool { letter == 32 || letter == 10 }

  /// The line that a letter stands on, without what separates it from the next.
  public func line(around index: Int) -> Range<Int> {
    guard
      let letters = block(of: index)?.places.lines.last(where: {
        $0.letters.lowerBound <= index
      })?.letters
    else { return 0..<0 }
    return letters.lowerBound..<letters.upperBound - 1
  }

  /// The whole lines that some letters stand on, from the top down.
  public func lines(touching letters: Range<Int>) -> [Range<Int>] {
    var lines: [Range<Int>] = []
    var index = letters.lowerBound
    while index < max(letters.upperBound, letters.lowerBound + 1), lines.count < 200 {
      let line = line(around: index)
      guard !line.isEmpty else { break }
      lines.append(line)
      index = line.upperBound + 1
    }
    return lines
  }

  /// The texts that some letters belong to, each up to where something else begins on the same line: the next cell of a
  /// table, a price at the right, or the dots that lead there.
  public func pieces(touching letters: Range<Int>) -> [Range<Int>] {
    var (low, high) = (0, pieces.count)
    while low < high {
      let middle = (low + high) / 2
      if pieces[middle].letters.upperBound > letters.lowerBound { high = middle } else { low = middle + 1 }
    }
    let end = max(letters.upperBound, letters.lowerBound + 1)
    return pieces[low...].prefix { $0.letters.lowerBound < end }.map(\.letters)
  }

  /// Where a text of one line is, as high as its own words. Something larger can stand on the same line.
  public func area(ofPiece piece: Range<Int>) -> CGRect? {
    guard let area = areas(of: piece, except: []).first, let words = wordAreas(of: piece, except: []).first else {
      return nil
    }
    let own = area.intersection(words)
    return own.isEmpty ? nil : own
  }

  /// Whether one text can take the place of all that some letters belong to: a single piece of a line, or several lines with
  /// nothing else beside them or between them.
  public func canBeOne(around letters: Range<Int>) -> Bool {
    let touched = pieces(touching: letters)
    guard let first = touched.first, let last = touched.last, touched.count > 1 else { return !touched.isEmpty }
    let all = first.lowerBound..<last.upperBound
    guard !pieces.contains(where: { all.contains($0.letters.lowerBound) && $0.letters != first && !$0.isFirst }) else {
      return false
    }
    let whole = words.reduce(CGRect.null) { $1.letters.overlaps(all) ? $0.union($1.area) : $0 }
    return !words.contains {
      !$0.letters.overlaps(all) && whole.contains(CGPoint(x: $0.area.midX, y: $0.area.midY))
    }
  }

  /// What a text of one line says, to be written again in its place.
  public func written(_ piece: Range<Int>) -> String {
    let all = text as NSString
    return words.filter { $0.letters.overlaps(piece) }.reduce(into: "") { written, word in
      if !written.isEmpty { written += String(repeating: " ", count: word.spaces) }
      written += all.substring(with: NSRange(word.letters))
    }
  }

  /// Whether two lines that follow each other belong to different paragraphs.
  public func isBroken(between line: Range<Int>, and next: Range<Int>) -> Bool {
    let part = (text as NSString).substring(with: NSRange(line.upperBound..<max(next.lowerBound, line.upperBound)))
    return part.contains(where: \.isNewline)
  }

  /// The place a line further up or down that is nearest to where a letter stands.
  public func index(from index: Int, up: Bool) -> Int {
    let line = line(around: index)
    if up ? line.lowerBound == 0 : line.upperBound >= count { return up ? 0 : count }
    let next = self.line(around: up ? line.lowerBound - 1 : line.upperBound + 1)
    let here = caret(before: index)
    let there = caret(before: next.lowerBound)
    // Measured along the line, whichever way the page lies.
    let isUpright = here.height >= here.width
    let point =
      isUpright
      ? CGPoint(x: here.midX, y: there.midY) : CGPoint(x: there.midX, y: here.midY)
    let found = block(of: next.lowerBound)?.places.index(at: point) ?? next.lowerBound
    return min(max(found, next.lowerBound), next.upperBound)
  }

  /// The next place to the left or the right, or the next word.
  public func index(from index: Int, forward: Bool, byWord: Bool) -> Int {
    let all = text as NSString
    if byWord {
      return forward
        ? words.first { $0.letters.upperBound > index }?.letters.upperBound ?? count
        : words.last { $0.letters.lowerBound < index }?.letters.lowerBound ?? 0
    }
    if forward {
      guard index < all.length else { return all.length }
      return all.rangeOfComposedCharacterSequence(at: index).upperBound
    }
    return index > 0 ? all.rangeOfComposedCharacterSequence(at: index - 1).location : 0
  }

  // MARK: What is under black

  /// What some letters say, as it should be pasted somewhere else.
  public func text(of letters: Range<Int>, except black: [CGRect]) -> String {
    let all = text as NSString
    return visible(letters, except: black).map { part in
      let written = all.substring(with: NSRange(part))
      let hidden = unwritten.filter(part.contains)
      guard !hidden.isEmpty else { return written }
      let letters = Array(written.utf16).enumerated().filter {
        !hidden.contains(part.lowerBound + $0.offset)
      }
      return String(decoding: letters.map(\.element), as: UTF16.self)
    }.joined()
  }

  /// The same letters without the words under a black area. Such a word is left out as a whole, also
  /// if only a part of it is covered.
  public func visible(_ letters: Range<Int>, except black: [CGRect]) -> [Range<Int>] {
    let letters = letters.clamped(to: 0..<count)
    guard !black.isEmpty else { return letters.isEmpty ? [] : [letters] }
    let all = text as NSString
    var parts: [Range<Int>] = []
    var from = letters.lowerBound
    for word in words where word.letters.overlaps(letters) {
      guard Self.isCovered(word.area, by: black) else { continue }
      if word.letters.lowerBound > from { parts.append(from..<word.letters.lowerBound) }
      // The space after it goes as well. A line break still separates what is left.
      let end = word.letters.upperBound
      from = end < all.length && all.character(at: end) == 32 ? end + 1 : end
    }
    if from < letters.upperBound { parts.append(from..<letters.upperBound) }
    // Only what separated them may be left.
    let isLeft = parts.contains { part in part.contains { !Self.isSpace(all.character(at: $0)) } }
    return isLeft ? parts : []
  }

  /// The words of which nothing is covered, as they are in the file. Of a word that stands for several texts, such as a
  /// label, the dots behind it and a number, what is covered is left out and the rest stays.
  public func visibleWords(except black: [CGRect]) -> [(text: String, area: CGRect)] {
    let all = text as NSString
    var found: [(text: String, area: CGRect)] = []
    var isWhole = false
    for word in words {
      let goesOn = word.goesOn && isWhole
      isWhole = !Self.isCovered(word.area, by: black)
      guard isWhole else { continue }
      let part = all.substring(with: NSRange(word.letters))
      if goesOn, let last = found.last {
        found[found.count - 1] = (last.text + part, last.area.union(word.area))
      } else {
        found.append((part, word.area))
      }
    }
    return found
  }

  /// A black area is drawn with a little room round its words, which doesn't cover the ones beside
  /// them.
  private static func isCovered(_ word: CGRect, by black: [CGRect]) -> Bool {
    let room = min(min(word.width, word.height) * 0.2, 2)
    return black.contains { $0.intersects(word.insetBy(dx: room, dy: room)) }
  }
}

extension PrintedText {
  /// Marks some letters, each line exactly as high as it is. Nil if none of them can be seen.
  public func highlight(of letters: Range<Int>, except black: [CGRect]) -> Highlight? {
    let areas = areas(of: letters, except: black)
    guard !areas.isEmpty else { return nil }
    return Highlight(areas, turn: turn(at: letters.lowerBound))
  }

  /// The letters that a highlight lies on, or nil if it was moved somewhere else.
  public func letters(under highlight: Highlight) -> Range<Int>? {
    guard let (start, end) = highlight.ends else { return nil }
    let (from, to) = (index(at: start), index(at: end))
    guard from < to, let found = self.highlight(of: from..<to, except: []), let (first, last) = found.ends
    else { return nil }
    let isThere = [(first, start), (last, end)].allSatisfy { $0.distance(to: $1) < 2 }
    return isThere ? from..<to : nil
  }
}
