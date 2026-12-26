import CoreGraphics
import CoreText
import Foundation
import PDFKit

/// One line of printed words, measured as if it ran from the left to the right.
struct PrintedLine {
  let words: [PrintedText.Word]
  /// Which way it runs on the page as it is seen.
  let turn: QuarterTurn
  /// From the start of the first word to the end of the last, before the turn.
  let area: CGRect
  /// Where each of the words is, before the turn.
  let places: [CGRect]
  /// Which of them follow the one before without a space in the file.
  let goOn: [Bool]
  /// Where the caret is before each letter and each space, and after the last one, from the left.
  let offsets: [CGFloat]
  private let firstWidth: CGFloat

  init?(_ parts: [LettersOfPage.Part]) {
    guard let first = parts.first?.word else { return nil }
    let words = parts.map(\.word)
    let places = parts.map(\.places)
    turn = Self.direction(of: words, places)
    let upright = turn.aboutOrigin.inverted()
    let areas = words.map { $0.area.applying(upright) }
    let area = areas.reduce(CGRect.null) { $0.union($1) }
    var offsets: [CGFloat] = []
    for (word, (known, whole)) in zip(words, zip(places, areas)) {
      offsets += Self.offsets(in: word.text, known.map { $0.applying(upright) }, whole).map {
        $0 - area.minX
      }
      // Before the space is after the word.
      offsets.append(whole.maxX - area.minX)
    }
    offsets.append(offsets.last ?? 0)
    (self.words, self.area, self.places, self.offsets) = (words, area, areas, offsets)
    goOn = parts.map(\.goesOn)
    firstWidth = first.area.applying(upright).width
  }

  // MARK: Letters

  /// Where each letter of a word begins.
  private static func offsets(in text: String, _ places: [CGRect], _ whole: CGRect) -> [CGFloat] {
    let count = text.utf16.count
    guard places.count == count else {
      // A picture of print has no letters of its own. Those of the system font are about as wide, if
      // they are as wide together.
      let line = CTLineCreateWithAttributedString(Lettering.attributed(text, size: 12, colour: nil))
      let width = max(CTLineGetTypographicBounds(line, nil, nil, nil), 0.01)
      return (0..<count).map {
        whole.minX + CTLineGetOffsetForStringIndex(line, $0, nil) / width * whole.width
      }
    }
    var starts = places.map(\.minX)
    // Letters that are drawn as one, such as fi, share its width.
    var from = 0
    while from < count {
      let end = (from..<count).first { places[$0] != places[from] } ?? count
      for index in from..<end {
        starts[index] += places[from].width * CGFloat(index - from) / CGFloat(end - from)
      }
      from = end
    }
    return starts
  }

  private static func direction(
    of words: [PrintedText.Word], _ places: [[CGRect]]
  ) -> QuarterTurn {
    let known = places.joined()
    let boxes = known.isEmpty ? words.map(\.area) : Array(known)
    guard let first = boxes.first, let last = boxes.last else { return .none }
    let (across, up) = (last.midX - first.midX, last.midY - first.midY)
    if across == 0, up == 0 { return first.width >= first.height ? .none : QuarterTurn(1) }
    if abs(across) >= abs(up) { return across > 0 ? .none : QuarterTurn(2) }
    return QuarterTurn(up < 0 ? 1 : 3)
  }

  // MARK: Lines that belong together

  /// What separates a line from the next when both are copied.
  enum End {
    /// The line was full, and the sentence goes on.
    case soft
    case hard
    /// A word goes on.
    case hyphen
  }

  /// Lines of about the same size, close under one another.
  static func paragraphs(_ lines: [PrintedLine]) -> [[PrintedLine]] {
    var groups: [[PrintedLine]] = []
    for line in lines {
      if let last = groups.last?.last, line.follows(last) {
        groups[groups.count - 1].append(line)
      } else {
        groups.append([line])
      }
    }
    return groups
  }

  private func follows(_ other: PrintedLine) -> Bool {
    let (higher, lower) = (max(area.height, other.area.height), min(area.height, other.area.height))
    let step = other.area.midY - area.midY
    return turn == other.turn && lower > higher * 0.75 && step > lower * 0.5 && step < higher * 1.7
      && area.minX < other.area.maxX && other.area.minX < area.maxX
  }

  func end(before next: PrintedLine, in group: [PrintedLine]) -> End {
    let right = group.map(\.area.maxX).max() ?? area.maxX
    let space = area.height * 0.25
    // Where the next word would have fitted, someone ended the line on purpose.
    guard area.maxX + space + next.firstWidth > right - space else { return .hard }
    let length = words.reduce(0) { $0 + $1.text.count + 1 }
    // The longest line of an address is full as well. Lines of a paragraph are longer than that, or
    // there are several that end in the same place.
    let isColumn =
      length >= 25 && group.count { $0.area.maxX > right - area.height * 2.5 } > 1
    guard length >= 45 || isColumn, !next.beginsItem,
      beginsItem || next.area.minX < area.minX + area.height * 0.8
    else { return .hard }
    return words.last?.text.last.map { "-\u{AD}\u{2010}".contains($0) } == true ? .hyphen : .soft
  }

  /// Whether it begins with the sign or the number of an item in a list.
  private var beginsItem: Bool { words.count > 1 && Self.isMarker(words[0].text) }

  static func isMarker(_ first: String) -> Bool {
    if "•‣◦·–—-*".contains(first) { return true }
    guard let last = first.last, ".)".contains(last), first.count <= 4 else { return false }
    let name = first.dropLast().drop { $0 == "(" }
    return name.allSatisfy(\.isNumber) || name.count == 1 && name.allSatisfy(\.isLetter)
  }
}

/// The places of single letters, as the file of a page has them.
struct LettersOfPage {
  /// For each word, everywhere it is written: one place for each of its UTF-16 units.
  private var known: [String: [[CGRect]]] = [:]

  init(_ page: Page) {
    guard let (file, index) = page.source else { return }
    let place = page.fromFile
    known =
      file.withPage(index) { content in
        let text = (content.string ?? "") as NSString
        var known: [String: [[CGRect]]] = [:]
        var word: (start: Int, places: [CGRect]) = (0, [])
        func finish(at end: Int) {
          if !word.places.isEmpty {
            let written = text.substring(with: NSRange(word.start..<end))
            known[written, default: []].append(word.places)
          }
          word = (end, [])
        }
        var at = 0
        while at < text.length {
          let letter = text.rangeOfComposedCharacterSequence(at: at)
          let isSpace = text.rangeOfCharacter(from: .whitespacesAndNewlines, range: letter)
          if isSpace.location == NSNotFound {
            let box = content.selection(for: letter)?.bounds(for: content) ?? .null
            word.places += Array(repeating: box.applying(place), count: letter.length)
          } else {
            finish(at: at)
            word.start = letter.upperBound
          }
          at = letter.upperBound
        }
        finish(at: text.length)
        return known
      } ?? [:]
  }

  /// Nil if the file doesn't have this word here, such as one that was read from a picture.
  func places(of word: PrintedText.Word) -> [CGRect]? {
    let middle = CGPoint(x: word.area.midX, y: word.area.midY)
    return known[word.text]?.first { places in
      places.reduce(CGRect.null) { $0.union($1) }.contains(middle)
        && places.allSatisfy { !$0.isNull }
    }
  }

  // MARK: Words that aren't one

  /// A word, or a part of one that stands by itself.
  struct Part {
    var word: PrintedText.Word
    /// Of each of its letters. Empty if the file doesn't have it.
    var places: [CGRect]
    /// It follows the part before it without a space.
    var goesOn = false
  }

  /// A word as it stands on the page. The text of a file has no space everywhere where people see one: *Rent−* can be the
  /// name of a row and, at the other end of it, the sign before the amount. *Total.....$40.00* are two texts as well.
  func parts(of word: PrintedText.Word) -> [Part] {
    guard let places = places(of: word), let size = word.size, places.count == word.text.utf16.count, places.count > 1,
      word.source.map({ $0.range.count == places.count }) ?? true
    else { return [Part(word: word, places: places(of: word) ?? [])] }
    let whole = [Part(word: word, places: places)]
    // Only where it runs from the left to the right, as nearly everything does that anybody changes.
    guard places[places.count - 1].midX - places[0].midX > abs(places[places.count - 1].midY - places[0].midY) else {
      return whole
    }
    let text = word.text as NSString
    let dots = Self.dots(in: word.text)
    var (known, cuts) = (places, dots.flatMap { [$0.lowerBound, $0.upperBound] })
    let most = max(size * 1.5, word.area.height * 0.9)
    for index in places.indices.dropLast() where places[index].width + places[index + 1].width > most {
      let (left, right) = (places[index], places[index + 1])
      guard left != right else { continue }
      // PDFKit parts the gap between the letters on its two sides. How wide these are the font says.
      func width(_ index: Int) -> CGFloat {
        let letter = text.substring(with: text.rangeOfComposedCharacterSequence(at: index))
        return min(FontWidths.width(of: letter, in: word.font) * size, places[index].width)
      }
      let (first, last) = (width(index), width(index + 1))
      let gap = max(size, FontWidths.width(of: " ", in: word.font) * size * 2.5)
      guard min(left.width - first, right.width - last) > gap * 0.35, left.width - first + right.width - last > gap
      else { continue }
      known[index].size.width = first
      known[index + 1] = CGRect(x: right.maxX - last, y: right.minY, width: last, height: right.height)
      cuts.append(index + 1)
    }
    let ends = Set(cuts).subtracting([0, places.count]).sorted()
    guard !ends.isEmpty else { return whole }
    return zip([0] + ends, ends + [places.count]).map { from, to in
      var part = word
      part.text = text.substring(with: NSRange(from..<to))
      let across = known[from..<to].reduce(CGRect.null) { $0.union($1) }
      part.area = CGRect(x: across.minX, y: word.area.minY, width: across.width, height: word.area.height)
      if let start = word.source?.range.lowerBound { part.source?.range = start + from..<start + to }
      return Part(word: part, places: Array(known[from..<to]), goesOn: from > 0)
    }
  }

  /// The rows of dots in a word that has something else as well, in UTF-16 units.
  private static func dots(in text: String) -> [Range<Int>] {
    var (found, start): ([Range<Int>], String.Index?) = ([], nil)
    func end(at index: String.Index) {
      if let from = start, PrintedLine.weight(ofDots: text[from..<index]) ?? 0 >= PrintedLine.leastDots {
        found.append(from.utf16Offset(in: text)..<index.utf16Offset(in: text))
      }
      start = nil
    }
    for index in text.indices {
      if PrintedLine.weight(ofDots: text[index...index]) == nil { end(at: index) } else { start = start ?? index }
    }
    end(at: text.endIndex)
    return found
  }
}
