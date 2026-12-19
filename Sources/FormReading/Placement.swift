import AppKit
import CoreText
import Foundation

/// Where every letter of an answer goes, in page points.
public struct Placement: @unchecked Sendable {
  // Core Text fonts never change once made and may be used from several threads, so sending one is safe.

  /// Letters that share a font. Letters the chosen font doesn't have come from another one.
  public struct Run {
    public let font: CTFont
    public let glyphs: [CGGlyph]
    /// The left end of each letter's foot.
    public let origins: [CGPoint]
  }

  public let runs: [Run]
  public let textSize: CGFloat
  /// The direction the text runs in, in radians counterclockwise.
  public let angle: CGFloat
  /// What there was no room for, even at the smallest size. It is never drawn past the blank.
  public let remainder: String

  public var fits: Bool { remainder.isEmpty }

  /// Draws the letters in the current fill colour, in a context measured in page points.
  public func draw(in context: CGContext) {
    context.saveGState()
    defer { context.restoreGState() }
    let turn = CGAffineTransform(rotationAngle: angle)
    context.textMatrix = turn
    let back = turn.inverted()
    for run in runs {
      let positions = run.origins.map { $0.applying(back) }
      CTFontDrawGlyphs(run.font, run.glyphs, positions, run.glyphs.count, context)
    }
  }
}

public struct PlacementStyle: Sendable {
  /// The PostScript name of a font on this Mac. Nothing means the Mac's own font.
  public var fontName: String?
  /// Text never gets smaller than this to make it fit.
  public var minimumSize: CGFloat
  /// Used instead of the blank's own comfortable size.
  public var preferredSize: CGFloat?

  public init(fontName: String? = nil, minimumSize: CGFloat = 6, preferredSize: CGFloat? = nil) {
    self.fontName = fontName
    self.minimumSize = minimumSize
    self.preferredSize = preferredSize
  }
}

extension Blank {
  /// Works out where an answer goes: on the line, one letter to a square, or in the middle of the box.
  public func placement(of text: String, style: PlacementStyle = PlacementStyle()) -> Placement {
    let setter = Typesetter(blank: self, style: style)
    let text = String(text.prefix(Limits.placedCharacters)).precomposedStringWithCanonicalMapping
    switch kind {
    case .tick: return setter.mark(text)
    case .comb: return setter.comb(text)
    case .block: return setter.block(text)
    case .line, .signature: return groups.count > 1 ? setter.parts(text) : setter.line(text)
    }
  }
}

/// Text set at one size, measured from its own start.
private struct SetText {
  struct Piece {
    var font: CTFont
    var glyphs: [CGGlyph]
    var positions: [CGPoint]
  }

  var pieces: [Piece] = []
  var width: CGFloat = 0
  /// The outline of the ink itself.
  var ink = CGRect.null

  init(_ line: CTLine) {
    width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) - CGFloat(CTLineGetTrailingWhitespaceWidth(line))
    for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
      let count = CTRunGetGlyphCount(run)
      guard count > 0 else { continue }
      var glyphs = [CGGlyph](repeating: 0, count: count)
      var positions = [CGPoint](repeating: .zero, count: count)
      CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
      CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
      let attributes = CTRunGetAttributes(run) as NSDictionary
      // The two font types are the same object. Only this one can be asked for safely.
      guard let font = attributes[kCTFontAttributeName as String] as? NSFont else { continue }
      var bounds = [CGRect](repeating: .zero, count: count)
      CTFontGetBoundingRectsForGlyphs(font, .horizontal, glyphs, &bounds, count)
      for (box, position) in zip(bounds, positions) where box.width > 0 {
        ink = ink.union(box.offsetBy(dx: position.x, dy: position.y))
      }
      pieces.append(Piece(font: font, glyphs: glyphs, positions: positions))
    }
  }
}

private struct Typesetter {
  let blank: Blank
  let style: PlacementStyle

  private var size: CGFloat { min(400, max(1, style.preferredSize ?? blank.textSize)) }
  private var floor: CGFloat { min(size, max(1, style.minimumSize)) }

  private func font(_ size: CGFloat) -> CTFont {
    if let name = style.fontName { return CTFontCreateWithName(name as CFString, size, nil) }
    return CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
  }

  private func styled(_ text: String, _ size: CGFloat) -> NSAttributedString {
    let key = NSAttributedString.Key(kCTFontAttributeName as String)
    let usesFillColor = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)
    return NSAttributedString(string: text, attributes: [key: font(size), usesFillColor: true])
  }

  private func set(_ text: String, _ size: CGFloat) -> SetText {
    SetText(CTLineCreateWithAttributedString(styled(text, size)))
  }

  /// Letters set from `start` along a direction, as runs in page points.
  private func runs(_ text: SetText, from start: CGPoint, angle: CGFloat) -> [Placement.Run] {
    let toPage = CGAffineTransform(rotationAngle: angle).concatenating(
      CGAffineTransform(translationX: start.x, y: start.y))
    return text.pieces.map { piece in
      Placement.Run(font: piece.font, glyphs: piece.glyphs, origins: piece.positions.map { $0.applying(toPage) })
    }
  }

  private func nothing(_ rest: String) -> Placement {
    Placement(runs: [], textSize: size, angle: blank.angle, remainder: rest)
  }

  // MARK: - Geometry

  /// The size of a rect as the writer sees it. On a page lying on its side, width and height swap.
  private func seen(_ rect: CGRect) -> CGSize {
    let quarter = Int((blank.angle / (.pi / 2)).rounded())
    return quarter % 2 != 0 ? CGSize(width: rect.height, height: rect.width) : rect.size
  }

  /// A point given from the middle of a rect, along and across the writing.
  private func point(_ along: CGFloat, _ across: CGFloat, from middle: CGPoint) -> CGPoint {
    CGPoint(
      x: middle.x + along * cos(blank.angle) - across * sin(blank.angle),
      y: middle.y + along * sin(blank.angle) + across * cos(blank.angle))
  }

  /// Where one line of writing starts, how long it may be and which way it runs.
  private func rest(_ baseline: Blank.Baseline, size: CGFloat) -> (start: CGPoint, width: CGFloat, angle: CGFloat) {
    var start = baseline.start
    let width = hypot(baseline.end.x - start.x, baseline.end.y - start.y)
    let angle = width > 0 ? atan2(baseline.end.y - start.y, baseline.end.x - start.x) : blank.angle
    if !blank.isRuled, blank.baselines.count == 1, blank.kind != .signature {
      // In a box, capitals sit exactly halfway up, whatever font they are in.
      let middle = CGPoint(x: blank.rect.midX, y: blank.rect.midY)
      let drop = (start.x - middle.x) * sin(blank.angle) - (start.y - middle.y) * cos(blank.angle)
      let shift = drop - CTFontGetCapHeight(font(size)) / 2
      start.x -= shift * sin(blank.angle)
      start.y += shift * cos(blank.angle)
    }
    // The first letter doesn't start right at the end of the line.
    let inset = min(2, width * 0.04)
    start.x += inset * cos(angle)
    start.y += inset * sin(angle)
    return (start, max(0, width - inset * 2), angle)
  }

  // MARK: - Lines

  func line(_ text: String) -> Placement {
    let text = text.split(whereSeparator: \.isNewline).joined(separator: " ")
    guard !text.isEmpty else { return nothing("") }
    guard let baseline = blank.baselines.first else { return nothing(text) }
    let room = rest(baseline, size: size).width
    let natural = extent(set(text, size))
    var fitting = natural > room && natural > 0 ? max(floor, size * room / natural) : size
    // Letter spacing doesn't shrink quite evenly with the size, so the estimate may be a hair too large.
    while fitting > floor, extent(set(text, fitting)) > room { fitting = max(floor, fitting - 0.1) }
    let place = rest(baseline, size: fitting)
    let (kept, left) = split(text, at: fitting, to: place.width)
    let line = set(kept, fitting)
    return Placement(
      runs: runs(line, from: shifted(place.start, line, place.angle), angle: place.angle), textSize: fitting,
      angle: place.angle, remainder: left)
  }

  /// How far the text really reaches, counting letters that lean out on either side.
  private func extent(_ text: SetText) -> CGFloat {
    text.ink.isNull ? text.width : max(text.width, text.ink.maxX) - min(0, text.ink.minX)
  }

  private func shifted(_ start: CGPoint, _ text: SetText, _ angle: CGFloat) -> CGPoint {
    let lean = text.ink.isNull ? 0 : max(0, -text.ink.minX)
    return CGPoint(x: start.x + lean * cos(angle), y: start.y + lean * sin(angle))
  }

  /// As many whole characters as fit, and the rest.
  private func split(_ text: String, at size: CGFloat, to width: CGFloat) -> (String, String) {
    if extent(set(text, size)) <= width + 0.01 { return (text, "") }
    var low = 0
    var high = text.count
    while low < high {
      let middle = (low + high + 1) / 2
      if extent(set(String(text.prefix(middle)), size)) <= width { low = middle } else { high = middle - 1 }
    }
    return (String(text.prefix(low)), String(text.dropFirst(low)))
  }

  func block(_ text: String) -> Placement {
    guard !text.isEmpty else { return nothing("") }
    var fitting = size
    while true {
      let (placed, left) = fill(text, at: fitting)
      if left.isEmpty || fitting <= floor {
        return Placement(
          runs: placed, textSize: fitting,
          angle: blank.baselines.first.map { rest($0, size: fitting).angle } ?? blank.angle,
          remainder: left)
      }
      fitting = max(floor, fitting - 0.5)
    }
  }

  private func fill(_ text: String, at size: CGFloat) -> ([Placement.Run], String) {
    let baselines = blank.isRuled ? blank.baselines : openLines(at: size)
    let string = text as NSString
    let typesetter = CTTypesetterCreateWithAttributedString(styled(text, size))
    var found: [Placement.Run] = []
    var index = 0
    for baseline in baselines where index < string.length {
      let place = rest(baseline, size: size)
      guard let (line, count) = line(from: index, of: typesetter, to: place.width) else { break }
      found += runs(line, from: shifted(place.start, line, place.angle), angle: place.angle)
      index += count
    }
    let left = index < string.length ? string.substring(from: index) : ""
    return (found, left.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  /// As many words as fit on one line, counting letters that lean out on either side.
  private func line(from index: Int, of typesetter: CTTypesetter, to width: CGFloat) -> (SetText, Int)? {
    var room = width
    for _ in 0..<6 {
      var count = CTTypesetterSuggestLineBreak(typesetter, index, Double(room))
      guard count > 0 else { return nil }
      var line = SetText(CTTypesetterCreateLine(typesetter, CFRange(location: index, length: count)))
      if line.width > room + 0.01 {
        // A single word longer than the line is broken between letters.
        count = max(1, CTTypesetterSuggestClusterBreak(typesetter, index, Double(room)))
        line = SetText(CTTypesetterCreateLine(typesetter, CFRange(location: index, length: count)))
      }
      let excess = extent(line) - width
      if excess <= 0.01 { return (line, count) }
      // The system counts how far the pen moves. Letters of script fonts reach out further than that.
      room = min(room, line.width) - excess - 0.1
      if room <= 0 { return nil }
    }
    return nil
  }

  /// Lines of writing in an open box. Smaller text gets more of them.
  private func openLines(at size: CGFloat) -> [Blank.Baseline] {
    guard let first = blank.baselines.first else { return [] }
    let area = seen(blank.rect)
    let half = hypot(first.end.x - first.start.x, first.end.y - first.start.y) / 2
    let middle = blank.rect.middle
    let pitch = size * 1.5
    let count = max(1, min(400, Int((area.height - size * 0.7) / pitch)))
    return (0..<count).map { line in
      let height = area.height / 2 - size * 1.2 - CGFloat(line) * pitch
      return Blank.Baseline(start: point(-half, height, from: middle), end: point(half, height, from: middle))
    }
  }

  /// `__/__/____` takes the parts of a date, each in the middle of its own line.
  func parts(_ text: String) -> Placement {
    let pieces = dateParts(text, into: blank.groups.count)
    guard let pieces, let baseline = blank.baselines.first else { return line(text) }
    let areas = blank.groups.compactMap { $0.first }
    var fitting = size
    func isWide(_ size: CGFloat) -> Bool {
      zip(pieces, areas).contains { extent(set($0, size)) > seen($1).width }
    }
    while fitting > floor, isWide(fitting) { fitting = max(floor, fitting - 0.25) }
    if isWide(fitting) { return nothing(text) }
    let angle = rest(baseline, size: fitting).angle
    var found: [Placement.Run] = []
    for (piece, area) in zip(pieces, areas) {
      let line = set(piece, fitting)
      let middle = foot(below: area.middle, on: baseline)
      let lean = line.ink.isNull ? line.width / 2 : line.ink.midX
      let start = CGPoint(x: middle.x - lean * cos(angle), y: middle.y - lean * sin(angle))
      found += runs(line, from: start, angle: angle)
    }
    return Placement(runs: found, textSize: fitting, angle: angle, remainder: "")
  }

  /// The point of a baseline straight below (or above) another point.
  private func foot(below point: CGPoint, on baseline: Blank.Baseline) -> CGPoint {
    let dx = baseline.end.x - baseline.start.x
    let dy = baseline.end.y - baseline.start.y
    let length = dx * dx + dy * dy
    guard length > 0 else { return baseline.start }
    let along = ((point.x - baseline.start.x) * dx + (point.y - baseline.start.y) * dy) / length
    return CGPoint(x: baseline.start.x + along * dx, y: baseline.start.y + along * dy)
  }

  private static let separators = CharacterSet(charactersIn: "/-.–— \u{00A0}")

  /// The parts of an answer, if it has as many as the form has places for.
  private func dateParts(_ text: String, into count: Int) -> [String]? {
    let pieces = text.components(separatedBy: Self.separators.union(CharacterSet(charactersIn: "()")))
      .filter { !$0.isEmpty }
    if pieces.count == count { return pieces }
    let widths = blank.groups.map { $0.reduce(CGRect.null) { $0.union($1) } }.map { seen($0).width }
    // 5550100199 without anything between, in `(___) ___-____`: each place takes as many as it is wide.
    if blank.kind != .comb, pieces.count == 1, text.allSatisfy(\.isNumber), text.count >= 9, count >= 2,
      widths.allSatisfy({ $0 > 0 })
    {
      let each = widths.reduce(0, +) / CGFloat(text.count)
      var rest = Substring(text)
      return widths.indices.map { index in
        let length = index == widths.count - 1 ? rest.count : min(rest.count, Int((widths[index] / each).rounded()))
        defer { rest = rest.dropFirst(length) }
        return String(rest.prefix(length))
      }
    }
    // 12031985 without anything between: the widest place holds the year.
    guard count == 3, pieces.count == 1, text.allSatisfy(\.isNumber), text.count == 8 || text.count == 6 else {
      return nil
    }
    let widest = widths.indices.max { widths[$0] < widths[$1] } ?? 2
    var rest = Substring(text)
    return widths.indices.map { index in
      let length = index == widest ? text.count - 4 : 2
      defer { rest = rest.dropFirst(length) }
      return String(rest.prefix(length))
    }
  }

  // MARK: - Combs and ticks

  func comb(_ text: String) -> Placement {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let cells = blank.cells
    guard !text.isEmpty else { return nothing("") }
    guard !cells.isEmpty else { return nothing(text) }
    let (letters, left) = share(text)

    let width = cells.map { seen($0).width }.min() ?? 0
    var fitting = size
    func widest(_ size: CGFloat) -> CGFloat {
      letters.map { set($0.letter, size).ink }.map { $0.isNull ? 0 : $0.width }.max() ?? 0
    }
    while fitting > floor, widest(fitting) > width * 0.88 { fitting = max(floor, fitting - 0.25) }
    if widest(fitting) > width { return nothing(text) }

    var found: [Placement.Run] = []
    for (cell, letter) in letters where letter != " " {
      let shape = set(letter, fitting)
      guard !shape.ink.isNull else { continue }
      let middle = cells[cell].middle
      let start: CGPoint
      if blank.isRuled, let baseline = blank.baselines.first {
        let foot = foot(below: middle, on: baseline)
        start = CGPoint(x: foot.x - shape.ink.midX * cos(blank.angle), y: foot.y - shape.ink.midX * sin(blank.angle))
      } else {
        start = point(-shape.ink.midX, -CTFontGetCapHeight(font(fitting)) / 2, from: middle)
      }
      found += runs(shape, from: start, angle: blank.angle)
    }
    return Placement(runs: found, textSize: fitting, angle: blank.angle, remainder: left)
  }

  /// Which letter goes in which square, and what is left over.
  private func share(_ text: String) -> (letters: [(cell: Int, letter: String)], left: String) {
    let counts = blank.groups.map(\.count)
    let total = counts.reduce(0, +)
    if counts.count > 1, let pieces = dateParts(text, into: counts.count),
      zip(pieces, counts).allSatisfy({ $0.count <= $1 })
    {
      let areNumbers = pieces.allSatisfy { $0.allSatisfy(\.isNumber) }
      var letters: [(Int, String)] = []
      var first = 0
      for (piece, count) in zip(pieces, counts) {
        // A lone 3 for the day goes in the second square, as it would in 03.
        let start = areNumbers ? count - piece.count : 0
        for (place, letter) in piece.enumerated() { letters.append((first + start + place, String(letter))) }
        first += count
      }
      return (letters, "")
    }
    var characters = Array(text)
    let bare = characters.filter { $0.unicodeScalars.contains { !Self.separators.contains($0) } }
    // Slashes and spaces the form already prints between its squares don't need squares of their own.
    if bare.count <= total, characters.count > total || counts.count > 1 { characters = bare }
    let letters = characters.prefix(total).enumerated().map { ($0.offset, String($0.element)) }
    return (letters, String(characters.dropFirst(total)))
  }

  func mark(_ text: String) -> Placement {
    let mark = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)
    guard !mark.isEmpty else { return nothing("") }
    let area = seen(blank.rect)
    let side = min(area.width, area.height)
    let first = set(String(mark), size)
    guard !first.ink.isNull, first.ink.width > 0, first.ink.height > 0 else { return nothing(text) }
    let wanted = style.preferredSize == nil ? side * 0.78 : side
    let grown = size * wanted / max(first.ink.width, first.ink.height)
    let fitting = style.preferredSize == nil ? grown : min(size, grown)
    let shape = set(String(mark), fitting)
    let start = point(-shape.ink.midX, -shape.ink.midY, from: blank.rect.middle)
    return Placement(
      runs: runs(shape, from: start, angle: blank.angle), textSize: fitting, angle: blank.angle, remainder: "")
  }
}
