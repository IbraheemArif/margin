import CoreGraphics
import Foundation

/// A possible blank, in upright page space.
struct Candidate {
  /// What it was found from.
  enum Origin {
    case squares, tick, box, cell, room, line, underscores, dots, field
  }

  struct Line {
    var lo: CGFloat
    var hi: CGFloat
    /// Halfway along.
    var y: CGFloat
    var slope: CGFloat = 0
  }

  var kind: Blank.Kind
  var rect: CGRect
  var lines: [Line]
  /// The lines are printed, not just places in an open box.
  var isRuled = false
  var groups: [[CGRect]] = []
  var size: CGFloat
  var label: Label?
  var purpose: Blank.Purpose?
  var origin: Origin
  var sureness: Sureness
  var evidence = Blank.Evidence.printed
  /// There are words where a label would be, but they couldn't be read.
  var hasUnreadLabel = false
  var field: Blank.Field?
  /// How thick the printed line is. Lines that belong together look the same.
  var thickness: CGFloat = 0
  /// The words above or below it clearly name another blank.
  var isNamedLikeAnother = false
  /// How much around it says that someone signs here.
  var signing = 0.0
  /// See ``Blank/isNewToSign``.
  var isNewToSign = false
  /// How sure it can get, however much the page speaks for it. See ``BlankFinder/Standing``.
  var ceiling: Double?
  /// One of many squares that share their walls.
  var isInGrid = false
  /// The table it is a cell of.
  var table: Int?

  /// The line below the whole row, where its name stands at the start of one.
  var row: CGRect?

  /// The box around it, where a blank is only part of one.
  var frame: CGRect?

  var isTyped: Bool { origin == .underscores || origin == .dots }
  var isSigned: Bool { signing > 1.45 }

  /// The blank together with the words that name it.
  var extent: CGRect {
    guard let label else { return rect }
    // The heading of a table column names cells that are nowhere near it.
    let gap = max(label.rect.minY - rect.maxY, rect.minY - label.rect.maxY)
    return gap < 16 ? rect.union(label.rect) : rect
  }
}

struct Label {
  var text: String
  var side: Blank.Side
  var rect: CGRect
  var size: CGFloat
  /// Its last line, if the lines before it were only added so that a person knows what is meant.
  var ending: String?
  /// Where the feet of its letters are, near enough.
  var baseline: CGFloat { rect.minY + rect.height * 0.22 }
}

/// Decides which of the things printed on a page are places to write.
///
/// The steps run from the most telling shapes to the least: rows of squares, tables, boxes, tick boxes,
/// then single lines. Whatever one step uses up is gone for the next.
struct BlankFinder {
  let page: CGRect
  let picture: Picture
  let isScan: Bool
  let fit: Fit
  let words: [Word]
  let phrases: [Phrase]
  let wordBands: Bands<Word>
  let phraseBands: Bands<Phrase>
  let level: [Rule]
  let upright: [Rule]
  let levelBands: Bands<Rule>
  let uprightBands: Bands<Rule>
  let fillBands: Bands<CGRect>
  let faces: [Face]
  let faceGroups: [Int]
  /// The level lines that are a side of some closed space.
  let edges: Set<Int>
  let frames: [Frame]
  let frameBands: Bands<CGRect>
  let fills: [Frame]
  let drawings: Bands<CGRect>
  let pictures: [CGRect]
  let closedBoxes: Bands<CGRect>
  let covered: Bands<CGRect>
  /// Where there are words on this page.
  let content: CGRect
  /// How wide the text on this page runs.
  let contentWidth: CGFloat
  /// The size most of it is set in.
  let textSize: CGFloat
  let watch: Watch
  let heard = Heard()

  var candidates: [Candidate] = []
  /// How much the whole page looks as if someone should write on it, from 0 to 1.
  private(set) var formLikelihood: Double = 0

  /// `covered` is where something was already added on top of the page, such as typed notes.
  init(
    page: CGRect, text: PageText, shapes: Shapes, picture: Picture, isScan: Bool, covered: [CGRect],
    watch: Watch
  ) throws {
    self.page = page
    self.picture = picture
    self.isScan = isScan
    self.watch = watch
    fit = isScan ? .scanned : .drawn
    words = text.words

    var pieces = Lattice.joined(shapes.level, fit: fit)
    if isScan {
      let standing = Bands(text.words) { $0.rect }
      pieces = Self.dotsJoined(pieces, on: picture, around: standing)
      pieces = Lattice.joined(
        pieces.map { $0.source == .scanned ? picture.continued($0, under: standing) : $0 }, fit: fit
      ).flatMap { picture.parted($0, by: standing) }
    }
    var drawn = pieces.filter { rule in
      rule.source == .scanned || picture.shows(level: rule)
    }
    drawn += Self.edges(of: shapes.fills.map(\.rect), beside: drawn, on: picture)
    var upright = Lattice.joined(shapes.upright, fit: fit)
    if !isScan {
      let sides = Lattice.sides(of: shapes.frames.filter { $0.shape == .rounded }, around: drawn, and: upright)
      drawn += sides.level
      upright += sides.upright
    }
    let printed = Bands(text.words) { $0.rect }
    upright += Lattice.sides(for: drawn, upright: upright, fit: fit) { row in
      printed.touching(row).contains { row.contains($0.rect.middle) }
    }
    level = drawn + text.rules
    self.upright = upright
    levelBands = Bands(level) { $0.levelRect() }
    uprightBands = Bands(upright) { CGRect(x: $0.near, y: $0.lo, width: $0.thickness, height: $0.length) }
    faces = try Lattice.faces(level: drawn, upright: upright, fit: fit, watch: watch)
    faceGroups = Lattice.groups(of: faces, levelCount: drawn.count)
    edges = Set(faces.flatMap { [$0.bottom, $0.top] })
    frames = shapes.frames + text.frames
    frameBands = Bands(frames.map(\.rect)) { $0 }
    fills = shapes.fills
    fillBands = Bands(shapes.fills.map(\.rect)) { $0 }
    drawings = Bands(shapes.drawings) { $0 }
    pictures = shapes.pictures.map(\.area)
    closedBoxes = Bands(faces.map(\.rect) + frames.map(\.rect)) { $0 }
    self.covered = Bands(covered) { $0 }

    wordBands = Bands(words) { $0.rect }
    let walls = Bands(upright.filter { $0.length >= 8 }) {
      CGRect(x: $0.near, y: $0.lo, width: $0.thickness, height: $0.length)
    }
    phrases = PageText.withRunningText(
      PageText.withSidewaysText(
        PageText.phrases(words, upright: walls, frames: Bands(frames.map(\.rect)) { $0 })))
    phraseBands = Bands(phrases) { $0.rect }
    let content = phrases.reduce(CGRect.null) { $0.union($1.rect) }
    self.content = content.isNull ? page : content
    contentWidth = content.isNull ? page.width : max(content.width, page.width * 0.4)
    textSize = words.map(\.size).median
  }

  /// Where dark bands end, such as those with a white heading, if no line is drawn there as well.
  private static func edges(of fills: [CGRect], beside rules: [Rule], on picture: Picture) -> [Rule] {
    let known = Bands(rules) { $0.levelRect() }
    var found: [Rule] = []
    for fill in fills where (6...60).contains(fill.height) && fill.width >= 12 {
      guard let own = picture.look(at: fill.insetBy(dx: 1, dy: 1))?.ground, own < 190 else { continue }
      let below = CGRect(x: fill.minX + 1, y: fill.minY - 2, width: fill.width - 2, height: 1)
      guard let ground = picture.look(at: below)?.ground, ground - own >= 50 else { continue }
      let isDrawn = known.touching(CGRect(x: fill.minX, y: fill.minY - 2, width: fill.width, height: 4)).contains {
        overlap($0.along, fill.minX...fill.maxX) > fill.width * 0.8
      }
      if !isDrawn { found.append(Rule(lo: fill.minX, hi: fill.maxX, near: fill.minY, far: fill.minY, source: .edge)) }
    }
    return Lattice.joined(found, fit: .drawn)
  }

  /// A scan can lose a good part of a dotted line. What is left still belongs together if there is
  /// something faint in between, but no words.
  private static func dotsJoined(_ rules: [Rule], on picture: Picture, around words: Bands<Word>) -> [Rule] {
    var joined = rules.filter { !$0.isBroken }
    var open: Rule?
    for rule in rules.filter(\.isBroken).sorted(by: { ($0.across.rounded(), $0.lo) < ($1.across.rounded(), $1.lo) }) {
      if var last = open {
        let gap = CGRect(x: last.hi, y: rule.across - 0.6, width: max(0, rule.lo - last.hi), height: 1.2)
        let isFaint = { () -> Bool in
          guard gap.width > 6 else { return true }
          let hasWords = words.touching(CGRect(x: gap.minX, y: rule.across, width: gap.width, height: 4)).contains {
            $0.rect.midX > last.hi && $0.rect.midX < rule.lo
          }
          if hasWords { return false }
          guard let level = picture.mean(gap.insetBy(dx: 1, dy: 0)),
            let below = picture.mean(gap.offsetBy(dx: 0, dy: -2.6))
          else { return false }
          return below - level > 8
        }
        if abs(last.across - rule.across) < 1, gap.width < 45, rule.lo > last.lo, isFaint() {
          last.hi = max(last.hi, rule.hi)
          open = last
          continue
        }
        joined.append(last)
      }
      open = rule
    }
    if let open { joined.append(open) }
    return joined
  }

  /// What some words sound like. The same words come up many times, as the headings of a table do for each cell.
  func judge(_ text: String) -> Asking { heard.asking(of: text) }

  /// Upright lines that part the page into columns, without those between two boxes. One that closes boxes on one side
  /// only has another column on its other side.
  var partingWalls: [CGRect] {
    let sides = Set(faces.map(\.left)).intersection(faces.map(\.right))
    return upright.indices.filter { upright[$0].length >= 90 && !sides.contains($0) }.prefix(12).map { index in
      let wall = upright[index]
      return CGRect(x: wall.near, y: wall.lo, width: wall.thickness, height: wall.length)
    }
  }

  mutating func run(fields: [PageField]) throws {
    var boxes = try boxes()
    candidates += try dividedBoxes(&boxes)
    candidates += combs(from: &boxes)
    candidates += try openCombs()
    candidates += try ticks(from: &boxes)
    candidates += try cells(from: boxes)
    candidates += try writingLines()
    guard candidates.count <= Limits.candidates else { throw FormReadingError.tooComplex }
    removeRepeats()
    match(fields)
    try nameEverything()
    formLikelihood = try weighEverything()
    for index in candidates.indices { finish(&candidates[index]) }
  }

  // MARK: - Boxes

  struct Box {
    var rect: CGRect
    var shape = Frame.Shape.square
    var isShaded = false
    var isTyped = false
    /// The table it is part of, if any.
    var group: Int?
    var words: [Word] = []
    var isClear = true
    var isUsed = false
    /// What is left beside a printed `$` or `kg`, if that is all there is in the box.
    var rest: CGRect?
    /// There are boxes to tick in it, so it is a place to answer without being a blank itself.
    var holdsTicks = false
  }

  /// The darkest tint anyone would be expected to write on.
  var palest: Int { isScan ? ScanReader.paperLevel - 46 : 205 }

  /// Every closed shape on the page, with the words inside it.
  func boxes() throws -> [Box] {
    var found: [Box] = []
    let patches = Bands(frames.map(\.rect)) { $0 }
    for (index, face) in faces.enumerated() {
      // On a scan, the strokes of letters can happen to close a small space. A real box is also an
      // even patch of paper.
      if isScan, face.rect.width < 40, face.rect.height < 40, !isSame(face.rect, patches) { continue }
      // A wall that broke off on the scan makes two cells look like one. Their insides tell them apart.
      if isScan, isSeveral(face.rect, patches) { continue }
      found.append(Box(rect: face.rect, group: faceGroups[index]))
    }
    let known = Bands(found) { $0.rect }
    let knownRects = Bands(found.map(\.rect)) { $0 }
    for frame in frames where !isScan || !isSame(frame.rect, knownRects) {
      if isScan, isLetter(frame) { continue }
      // What is left over at the corners when a crooked page is turned straight.
      if isScan, !page.insetBy(dx: 3, dy: 3).contains(frame.rect) { continue }
      let table = isScan ? known.touching(frame.rect.insetBy(dx: -4, dy: -4)).first { $0.group != nil }?.group : nil
      found.append(Box(rect: frame.rect, shape: frame.shape, isTyped: frame.isTyped, group: table))
    }
    let outlined = Bands(found.map(\.rect)) { $0 }
    for fill in fills where isVisiblePanel(fill.rect) {
      let isOutlined = outlined.touching(fill.rect.insetBy(dx: 2, dy: 2)).contains {
        $0.overlap(with: fill.rect) > 0.8 * max($0.area, fill.rect.area)
      }
      if !isOutlined { found.append(Box(rect: fill.rect, shape: fill.shape, isShaded: true)) }
    }
    for index in found.indices {
      if index.isMultiple(of: 16) { try watch.check() }
      let rect = found[index].rect
      found[index].words = wordBands.touching(rect).filter { rect.contains($0.rect.middle) }
      if let rest = besideUnit(found[index]) {
        found[index].rest = rest
        found[index].words = []
      }
      if let rest = besideArrow(found[index]) { found[index].rest = rest }
      // The corners of a square around a circle lie outside the circle.
      let side = found[index].shape == .circle ? rect.width * 0.2 : 1.4
      let free = found[index].rest ?? rect
      let inside = free.insetBy(dx: min(side, free.width * 0.2), dy: min(side, free.height * 0.2))
      // Only small areas and areas without words can be judged by their ink alone.
      if !found[index].words.isEmpty, Self.isDateGuide(found[index].words.map(\.text).joined()),
        (10...40).contains(rect.height)
      {
        // `mm/dd/yyyy` in a box of a web form only says how to write it.
        found[index].isClear = !isCovered(rect)
        found[index].words = []
      } else if found[index].words.isEmpty {
        found[index].isClear =
          hasNoInk(inside) && !isCovered(free)
          && (picture.look(at: inside)?.ground ?? 255) >= palest - (found[index].isShaded ? 0 : 15)
      }
    }
    return found
  }

  /// The free part of a box that only says what the amount in it is counted in.
  private func besideUnit(_ box: Box) -> CGRect? {
    let rect = box.rect
    let text = box.words.map(\.text).joined(separator: " ")
    guard (1...2).contains(box.words.count), rect.width >= 30, rect.height >= 9, rect.height < 50, Self.isUnit(text),
      // `Hours` is the heading of a column, `h` is a unit.
      text.first?.isUppercase != true || text == text.uppercased()
    else { return nil }
    let sign = box.words.reduce(CGRect.null) { $0.union($1.rect) }
    if sign.midX < rect.minX + rect.width * 0.3 {
      return CGRect(x: sign.maxX + 1, y: rect.minY, width: rect.maxX - sign.maxX - 1, height: rect.height)
    }
    guard sign.midX > rect.minX + rect.width * 0.6 else { return nil }
    return CGRect(x: rect.minX, y: rect.minY, width: sign.minX - rect.minX - 1, height: rect.height)
  }

  /// A list to choose from is a box with nothing in it but an arrow at its end, which a web form prints as well. The
  /// same goes for the little calendar behind a date.
  private func besideArrow(_ box: Box) -> CGRect? {
    let rect = box.rect
    guard (12...36).contains(rect.height), rect.width >= rect.height * 2.5, box.rest == nil,
      box.words.isEmpty || Self.isDateGuide(box.words.map(\.text).joined())
    else { return nil }
    let end = CGRect(x: rect.maxX - 24, y: rect.minY + 1.4, width: 22.6, height: rect.height - 2.8)
    let start = CGRect(x: rect.minX + 1.4, y: rect.minY + 1.4, width: rect.width - 27, height: rect.height - 2.8)
    guard let ink = picture.look(at: end)?.ink, (0.01...0.35).contains(ink), !box.words.isEmpty || hasNoInk(start)
    else {
      return nil
    }
    return CGRect(x: rect.minX, y: rect.minY, width: rect.width - 25, height: rect.height)
  }

  /// Nothing written in a box. On a scan there can be some dust, but not enough of it to be a word.
  func hasNoInk(_ area: CGRect) -> Bool {
    guard isScan else { return picture.isEmpty(area) }
    guard let look = picture.look(at: area) else { return true }
    return look.ink <= 0.02 && look.ink * area.area <= 4 + area.area * 0.0005
  }

  private func isSeveral(_ rect: CGRect, _ others: Bands<CGRect>) -> Bool {
    let parts = others.touching(rect).filter {
      rect.insetBy(dx: -1.5, dy: -1.5).contains($0) && $0.width < rect.width * 0.8 && $0.height > rect.height * 0.8
    }
    return parts.count >= 2 && parts.reduce(0) { $0 + $1.width } > rect.width * 0.85
  }

  /// Whether one of `others` has nearly the same outline.
  private func isSame(_ rect: CGRect, _ others: Bands<CGRect>) -> Bool {
    others.touching(rect).contains { $0.overlap(with: rect) > 0.7 * max($0.area, rect.area) }
  }

  /// The inside of an o or a D rather than a box.
  private func isLetter(_ frame: Frame) -> Bool {
    guard frame.rect.width < 24, frame.rect.height < 24 else { return false }
    let isInWord = wordBands.touching(frame.rect).contains { word in
      word.text.count > 1 && word.rect.insetBy(dx: -1, dy: -1).contains(frame.rect.middle)
    }
    if isInWord { return true }
    guard frame.shape == .circle else { return false }
    let width = frame.rect.width
    // A circle to tick has words close by on one side at most.
    return !picture.isApart(frame.rect, by: max(2.6, width * 0.42))
      || !picture.isFreeOnOneSide(frame.rect, by: max(2.6, width * 0.8))
  }

  func isCovered(_ rect: CGRect) -> Bool {
    let shares = covered.touching(rect).map { $0.overlap(with: rect) / max(1, rect.area) }
    // Handwriting is many small pieces.
    return shares.contains { $0 > 0.3 } || shares.count >= 3 && shares.reduce(0, +) > 0.2
  }

  /// Whether a filled shape stands out from what is around it and is light enough to write on.
  func isVisiblePanel(_ rect: CGRect) -> Bool {
    guard rect.width >= 5, rect.height >= 5, rect.area < page.area * 0.5,
      let inside = picture.look(at: rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1)), inside.ground >= palest
    else { return false }
    let sides = [
      CGRect(x: rect.minX - 1.2, y: rect.minY, width: 0.8, height: rect.height),
      CGRect(x: rect.maxX + 0.4, y: rect.minY, width: 0.8, height: rect.height),
      CGRect(x: rect.minX, y: rect.minY - 1.2, width: rect.width, height: 0.8),
      CGRect(x: rect.minX, y: rect.maxY + 0.4, width: rect.width, height: 0.8),
    ]
    let different = sides.filter { side in
      guard let outside = picture.look(at: side) else { return false }
      return abs(outside.ground - inside.ground) >= 4
    }
    return different.count >= 3
  }
}
