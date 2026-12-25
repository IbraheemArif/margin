import CoreGraphics
import CoreText
import Foundation

/// Where every letter of some words is on the page, for a caret, a selection and clicks.
///
/// For words that were typed it comes from the same lines that are drawn, so a caret is never beside
/// its letter. `PrintedText` uses it for the words that were on the page before. Letters are counted
/// the way text views count them, in UTF-16 units.
public struct LetterPlaces: Sendable {
  struct Line: Sendable {
    var letters: Range<Int>
    /// From the top of the line to its foot, before any turn.
    let area: CGRect
    /// Where the caret is before each letter, and after the last one, from the left of the line.
    let offsets: [CGFloat]
  }

  let lines: [Line]
  private let count: Int
  private let placing: CGAffineTransform

  /// Lines that were measured elsewhere, from the left to the right and from the top down.
  /// `placing` puts them on the page. `count` is the number of letters in the whole text.
  init(_ lines: [Line], count: Int, placing: CGAffineTransform) {
    (self.lines, self.count, self.placing) = (lines, count, placing)
  }

  init(_ note: TextNote) {
    let box = note.turn.size(note.frame.size)
    placing = note.turn.placing(box, in: note.frame)
    let text = note.text as NSString
    count = text.length
    let font = Lettering.font(ofSize: note.size, note.look)
    let (ascent, descent) = (CTFontGetAscent(font), CTFontGetDescent(font))
    let advance = ascent + descent + CTFontGetLeading(font)
    guard count > 0 else {
      lines = [Self.empty(at: 0, baseline: box.height - ascent, ascent, descent)]
      return
    }

    let frame = CTFramesetterCreateFrame(
      Lettering.framesetter(note.text, size: note.size, note.look, note.alignment, pitch: note.pitch, colour: nil),
      CFRange(),
      CGPath(rect: CGRect(origin: .zero, size: box), transform: nil), nil)
    let set = CTFrameGetLines(frame) as? [CTLine] ?? []
    var origins = [CGPoint](repeating: .zero, count: set.count)
    CTFrameGetLineOrigins(frame, CFRange(), &origins)
    var lines = zip(set, origins).map { line, origin in
      let range = CTLineGetStringRange(line)
      let letters = range.location..<range.location + range.length
      return Line(
        letters: letters,
        area: CGRect(
          x: origin.x, y: origin.y - descent,
          width: CTLineGetTypographicBounds(line, nil, nil, nil),
          height: ascent + descent),
        offsets: (letters.lowerBound...letters.upperBound).map {
          CTLineGetOffsetForStringIndex(line, $0, nil)
        })
    }
    // Core Text makes no line for what comes after a last line break, but that is where typing goes on.
    if text.character(at: count - 1) == 10 {
      let last = origins.last?.y ?? box.height - ascent + advance
      lines.append(Self.empty(at: count, baseline: last - advance, ascent, descent))
    }
    self.lines = lines
  }

  private static func empty(
    at index: Int, baseline: CGFloat, _ ascent: CGFloat, _ descent: CGFloat
  ) -> Line {
    Line(
      letters: index..<index,
      area: CGRect(x: 0, y: baseline - descent, width: 0, height: ascent + descent), offsets: [0])
  }

  private func line(of index: Int) -> Line? {
    // At the place where a line was broken, the caret belongs to the next one.
    lines.last { $0.letters.lowerBound <= index } ?? lines.first
  }

  /// The caret before a letter, without a width of its own. Turned words have a turned caret.
  public func caret(before index: Int) -> CGRect {
    guard let line = line(of: index) else { return .null }
    let place = min(max(index - line.letters.lowerBound, 0), line.offsets.count - 1)
    return CGRect(
      x: line.area.minX + line.offsets[place], y: line.area.minY, width: 0,
      height: line.area.height
    ).applying(placing)
  }

  /// What a selection covers, one area for each line.
  public func areas(of letters: Range<Int>) -> [CGRect] { areas(of: letters) { _, _ in .null } }

  /// - Parameter reach: How far some letters of a line reach beyond that, before any turn.
  func areas(of letters: Range<Int>, reach: (Int, Range<Int>) -> CGRect) -> [CGRect] {
    lines.enumerated().compactMap { index, line in
      let part = letters.clamped(to: line.letters)
      guard !part.isEmpty else { return nil }
      let from = line.offsets[part.lowerBound - line.letters.lowerBound]
      let to = line.offsets[part.upperBound - line.letters.lowerBound]
      return CGRect(
        x: line.area.minX + min(from, to), y: line.area.minY, width: abs(to - from),
        height: line.area.height
      ).union(reach(index, part)).applying(placing)
    }
  }

  /// Each line from its left edge to its end, with room for one more letter.
  var lineAreas: [CGRect] {
    lines.map { line in
      CGRect(
        x: min(line.area.minX, 0), y: line.area.minY,
        width: max(line.area.maxX, 0) + line.area.height - min(line.area.minX, 0),
        height: line.area.height
      ).applying(placing)
    }
  }

  /// The place between two letters that is nearest to a point on the page.
  public func index(at point: CGPoint) -> Int {
    let point = point.applying(placing.inverted())
    guard
      let line = lines.min(by: {
        abs($0.area.midY - point.y) < abs($1.area.midY - point.y)
      })
    else { return 0 }
    let nearest = line.offsets.indices.min {
      abs(line.offsets[$0] + line.area.minX - point.x)
        < abs(line.offsets[$1] + line.area.minX - point.x)
    }
    let index = line.letters.lowerBound + (nearest ?? 0)
    // The last place of a broken line looks like the first one of the next, and would be drawn there.
    let isBroken = index == line.letters.upperBound && index < count && !line.letters.isEmpty
    return isBroken ? index - 1 : index
  }
}

extension TextNote {
  public var letterPlaces: LetterPlaces { LetterPlaces(self) }
}
