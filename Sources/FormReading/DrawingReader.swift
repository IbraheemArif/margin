import CoreGraphics

/// Reads the lines and boxes a page draws, straight from its own instructions, so their positions are
/// exact instead of measured from a picture.
///
/// It is also the first to look at a page, so it counts the work the page asks for. See ``Effort``.
final class DrawingReader {
  struct State {
    var matrix: CGAffineTransform
    var clip: CGRect
    var clipIsRound = false
    /// What lies inside, where only the outline of a box is let through.
    var ring: Frame?
    var lineWidth: CGFloat = 1
    var isDashed = false
    /// One dash and the gap after it, before the page's matrix.
    var dash: CGFloat = 0
    var lineEnds = 0
    var isSeeThrough = false
    var fill = Colour()
    var stroke = Colour()
    var font: Font?
    var fontSize: CGFloat = 0
    var leading: CGFloat = 0
    var textMode = 0
  }

  var state: State
  var effort: Effort
  let space: PageSpace
  private var saved: [State] = []
  /// Saved states that belong to the stream being read. One can't undo what its parent saved.
  private var savedHere = 0
  private var path = DrawnPath()
  private var clipIsPending = false
  private var shapes = Shapes()
  private var operators = 0
  private var pathPoints = 0
  private var nested = 0
  private var depth = 0
  /// Inside a pattern, a mask or a letter that is a drawing. What is found there counts as work, not as a line.
  private var isOnlyCounting = false
  private var lineMatrix = CGAffineTransform.identity
  private var clippingLetters = 0
  private var characters = 0
  private var order = 0
  private var dots: [CGRect] = []
  private(set) var stopped = false
  private let watch: Watch
  private let table: CGPDFOperatorTableRef?
  /// The stream being read.
  private(set) var contentStream: CGPDFContentStreamRef?
  /// What was found out about things the page uses again and again, by where they are kept.
  var known = Known()

  static func shapes(on page: CGPDFPage, in space: PageSpace, watch: Watch) throws -> Shapes {
    let reader = DrawingReader(space: space, watch: watch)
    defer { reader.finish() }
    guard let entries = page.dictionary, reader.isReasonable(page: entries) else { throw FormReadingError.tooComplex }
    let content = CGPDFContentStreamCreateWithPage(page)
    defer { CGPDFContentStreamRelease(content) }
    reader.read(content)
    try watch.check()
    if reader.stopped { throw FormReadingError.tooComplex }
    reader.shapes.effort = reader.effort.spent
    reader.joinDots()
    return reader.shapes
  }

  private init(space: PageSpace, watch: Watch) {
    self.space = space
    state = State(matrix: space.fromPage, clip: space.bounds.insetBy(dx: -2, dy: -2))
    effort = Effort(scale: Picture.scale(for: space.size, pixelsPerPoint: Limits.pixelsPerPoint))
    self.watch = watch
    table = Self.operatorTable()
  }

  private func finish() { if let table { CGPDFOperatorTableRelease(table) } }

  private func read(_ content: CGPDFContentStreamRef) {
    guard let table else { return }
    let outer = contentStream
    contentStream = content
    defer { contentStream = outer }
    let scanner = CGPDFScannerCreate(content, table, Unmanaged.passUnretained(self).toOpaque())
    defer { CGPDFScannerRelease(scanner) }
    // A damaged stream ends early. What was drawn before that is still on the page, so it counts.
    _ = CGPDFScannerScan(scanner)
  }

  func refuse() { stopped = true }

  // MARK: - Operators

  private enum Operator {
    case save, restore, concatenate, lineWidth, lineEnds, dash, graphicsState
    case move, line, curve, curveFromHere, curveToEnd, close, box
    case clip, skip, stroke, closeAndStroke, fill, fillAndStroke, closeFillAndStroke
    case object, inlinePicture, shading
    case fillSpace, strokeSpace, fillColour, strokeColour, plainFill, plainStroke
    case beginText, endText, font, textMode, leading, textMatrix, moveText, moveTextAndLead, nextLine
    case showText, showTexts, showNextLine
    /// Changes nothing here, but still takes time.
    case other
  }

  private static func operatorTable() -> CGPDFOperatorTableRef? {
    guard let table = CGPDFOperatorTableCreate() else { return nil }
    // A C callback can't carry a value with it, so each operator needs its own.
    CGPDFOperatorTableSetCallback(table, "q") { DrawingReader.perform(.save, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "Q") { DrawingReader.perform(.restore, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "cm") { DrawingReader.perform(.concatenate, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "w") { DrawingReader.perform(.lineWidth, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "J") { DrawingReader.perform(.lineEnds, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "d") { DrawingReader.perform(.dash, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "gs") { DrawingReader.perform(.graphicsState, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "m") { DrawingReader.perform(.move, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "l") { DrawingReader.perform(.line, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "c") { DrawingReader.perform(.curve, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "v") { DrawingReader.perform(.curveFromHere, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "y") { DrawingReader.perform(.curveToEnd, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "h") { DrawingReader.perform(.close, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "re") { DrawingReader.perform(.box, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "W") { DrawingReader.perform(.clip, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "W*") { DrawingReader.perform(.clip, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "n") { DrawingReader.perform(.skip, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "S") { DrawingReader.perform(.stroke, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "s") { DrawingReader.perform(.closeAndStroke, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "f") { DrawingReader.perform(.fill, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "F") { DrawingReader.perform(.fill, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "f*") { DrawingReader.perform(.fill, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "B") { DrawingReader.perform(.fillAndStroke, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "B*") { DrawingReader.perform(.fillAndStroke, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "b") { DrawingReader.perform(.closeFillAndStroke, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "b*") { DrawingReader.perform(.closeFillAndStroke, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "Do") { DrawingReader.perform(.object, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "EI") { DrawingReader.perform(.inlinePicture, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "sh") { DrawingReader.perform(.shading, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "cs") { DrawingReader.perform(.fillSpace, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "CS") { DrawingReader.perform(.strokeSpace, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "sc") { DrawingReader.perform(.fillColour, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "scn") { DrawingReader.perform(.fillColour, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "SC") { DrawingReader.perform(.strokeColour, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "SCN") { DrawingReader.perform(.strokeColour, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "g") { DrawingReader.perform(.plainFill, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "rg") { DrawingReader.perform(.plainFill, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "k") { DrawingReader.perform(.plainFill, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "G") { DrawingReader.perform(.plainStroke, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "RG") { DrawingReader.perform(.plainStroke, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "K") { DrawingReader.perform(.plainStroke, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "BT") { DrawingReader.perform(.beginText, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "ET") { DrawingReader.perform(.endText, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "Tf") { DrawingReader.perform(.font, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "Tr") { DrawingReader.perform(.textMode, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "TL") { DrawingReader.perform(.leading, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "Tm") { DrawingReader.perform(.textMatrix, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "Td") { DrawingReader.perform(.moveText, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "TD") { DrawingReader.perform(.moveTextAndLead, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "T*") { DrawingReader.perform(.nextLine, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "Tj") { DrawingReader.perform(.showText, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "TJ") { DrawingReader.perform(.showTexts, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "'") { DrawingReader.perform(.showNextLine, $0, $1) }
    CGPDFOperatorTableSetCallback(table, "\"") { DrawingReader.perform(.showNextLine, $0, $1) }
    for name in [
      "i", "j", "M", "ri", "Tc", "Tw", "Tz", "Ts", "BMC", "BDC", "EMC", "MP", "DP", "BX", "EX", "d0", "d1", "BI",
      "ID",
    ] {
      CGPDFOperatorTableSetCallback(table, name) { DrawingReader.perform(.other, $0, $1) }
    }
    return table
  }

  private static func perform(_ action: Operator, _ scanner: CGPDFScannerRef, _ info: UnsafeMutableRawPointer?) {
    guard let info else { return }
    let reader = Unmanaged<DrawingReader>.fromOpaque(info).takeUnretainedValue()
    if !reader.stopped {
      reader.operators += 1
      reader.effort.addInstruction()
      reader.perform(action, scanner)
      let hasAskedTooMuch =
        reader.effort.isTooMuch || reader.operators > Limits.operators
        || reader.shapes.count + reader.dots.count > Limits.shapes
        || reader.pathPoints > Limits.pathPoints || reader.characters > Limits.shownCharacters
      if hasAskedTooMuch || (reader.operators.isMultiple(of: 2048) && reader.watch.isOver) { reader.stopped = true }
    }
    if reader.stopped { ScannerStop.stop(scanner) }
  }

  private func perform(_ action: Operator, _ scanner: CGPDFScannerRef) {
    switch action {
    case .save: save()
    case .restore: restore()
    case .concatenate:
      guard let n = Self.numbers(6, from: scanner) else { return }
      state.matrix = CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
        .concatenating(state.matrix)
    case .lineWidth:
      if let n = Self.numbers(1, from: scanner) { state.lineWidth = abs(n[0]) }
    case .lineEnds:
      if let n = Self.numbers(1, from: scanner) { state.lineEnds = Int(max(0, min(2, n[0]))) }
    case .dash: readDash(scanner)
    case .graphicsState: readGraphicsState(scanner)
    case .move:
      if let n = Self.numbers(2, from: scanner) { path.move(to: point(n[0], n[1])) }
    case .line:
      if let n = Self.numbers(2, from: scanner) { path.line(to: point(n[0], n[1])) }
    case .curve:
      guard let n = Self.numbers(6, from: scanner) else { return }
      path.curve(to: point(n[4], n[5]), by: [point(n[0], n[1]), point(n[2], n[3])])
    case .curveFromHere, .curveToEnd:
      // The two differ only in which end the missing bend sits on, which changes no outline here.
      guard let n = Self.numbers(4, from: scanner) else { return }
      path.curve(to: point(n[2], n[3]), by: [point(n[0], n[1])])
    case .close: path.close()
    case .box:
      guard let n = Self.numbers(4, from: scanner) else { return }
      path.move(to: point(n[0], n[1]))
      path.line(to: point(n[0] + n[2], n[1]))
      path.line(to: point(n[0] + n[2], n[1] + n[3]))
      path.line(to: point(n[0], n[1] + n[3]))
      path.close()
    case .clip: clipIsPending = true
    case .skip: paint(fill: false, stroke: false)
    case .stroke: paint(fill: false, stroke: true)
    case .closeAndStroke: paint(fill: false, stroke: true, closing: true)
    case .fill: paint(fill: true, stroke: false)
    case .fillAndStroke: paint(fill: true, stroke: true)
    case .closeFillAndStroke: paint(fill: true, stroke: true, closing: true)
    case .object: drawObject(scanner)
    case .inlinePicture: drawInlinePicture(scanner)
    case .shading: drawShading(scanner)
    case .fillSpace: state.fill = colour(inSpaceFrom: scanner)
    case .strokeSpace: state.stroke = colour(inSpaceFrom: scanner)
    case .fillColour: state.fill.pattern = pattern(from: scanner, for: state.fill)
    case .strokeColour: state.stroke.pattern = pattern(from: scanner, for: state.stroke)
    case .plainFill: state.fill = Colour()
    case .plainStroke: state.stroke = Colour()
    case .beginText, .endText, .font, .textMode, .leading, .textMatrix, .moveText, .moveTextAndLead, .nextLine,
      .showText, .showTexts, .showNextLine:
      performText(action, scanner)
    case .other: break
    }
  }

  /// Takes `count` numbers off the stack, in the order they were written.
  private static func numbers(_ count: Int, from scanner: CGPDFScannerRef) -> [CGFloat]? {
    var found: [CGFloat] = []
    for _ in 0..<count {
      var value: CGPDFReal = 0
      guard CGPDFScannerPopNumber(scanner, &value), value.isFinite, abs(value) < 1e9 else { return nil }
      found.append(value)
    }
    return found.reversed()
  }

  private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    pathPoints += 1
    let point = CGPoint(x: x, y: y).applying(state.matrix)
    // Matrices multiply, so even small numbers can end up far outside anything that can be drawn.
    let limit = Limits.pageOffset * 10
    guard point.x.isFinite, point.y.isFinite else { return .zero }
    return CGPoint(x: max(-limit, min(limit, point.x)), y: max(-limit, min(limit, point.y)))
  }

  private func save() {
    guard saved.count < Limits.savedStates else { return }
    saved.append(state)
    savedHere += 1
  }

  private func restore() {
    guard savedHere > 0, let last = saved.popLast() else { return }
    state = last
    savedHere -= 1
  }

  private func readDash(_ scanner: CGPDFScannerRef) {
    var phase: CGPDFReal = 0
    var dashes: CGPDFArrayRef?
    guard CGPDFScannerPopNumber(scanner, &phase), CGPDFScannerPopArray(scanner, &dashes), let dashes else { return }
    setDash(dashes)
  }

  private func setDash(_ dashes: CGPDFArrayRef) {
    let count = CGPDFArrayGetCount(dashes)
    state.isDashed = count > 0
    state.dash = (0..<min(count, 32)).reduce(0) { sum, index in
      var value: CGPDFReal = 0
      return CGPDFArrayGetNumber(dashes, index, &value) && value.isFinite ? sum + abs(value) : sum
    }
    // A single number is a dash and a gap of the same length.
    if count == 1 { state.dash *= 2 }
  }

  private func readGraphicsState(_ scanner: CGPDFScannerRef) {
    guard let values = PDFValue.dictionary(resource: "ExtGState", from: scanner) else { return }
    if let width = PDFValue.number("LW", in: values) { state.lineWidth = abs(width) }
    if let ends = PDFValue.whole("LC", in: values) { state.lineEnds = ends }
    var dashes: CGPDFArrayRef?
    if let dash = PDFValue.array("D", in: values), CGPDFArrayGetArray(dash, 0, &dashes), let dashes { setDash(dashes) }
    var font: CGPDFArrayRef?
    var size: CGPDFReal = 0
    if CGPDFDictionaryGetArray(values, "Font", &font), let font, CGPDFArrayGetNumber(font, 1, &size) {
      state.fontSize = abs(size)
      var entries: CGPDFDictionaryRef?
      if CGPDFArrayGetDictionary(font, 0, &entries), let entries { state.font = self.font(entries) }
    }
    if let opacity = PDFValue.number("ca", in: values) ?? PDFValue.number("CA", in: values), opacity < 1 {
      state.isSeeThrough = true
    }
    if let blend = PDFValue.name("BM", in: values), blend != "Normal" { state.isSeeThrough = true }
    if let mask = PDFValue.dictionary("SMask", in: values), let group = PDFValue.stream("G", in: mask) {
      state.isSeeThrough = true
      effort.addLayer(state.clip)
      _ = cost(of: group, in: CGPDFScannerGetContentStream(scanner))
    }
  }

  // MARK: - Text

  private func performText(_ action: Operator, _ scanner: CGPDFScannerRef) {
    switch action {
    case .beginText:
      lineMatrix = .identity
      clippingLetters = 0
    case .endText:
      if clippingLetters > 0 { state.clipIsRound = true }
    case .font: readFont(scanner)
    case .textMode:
      if let n = Self.numbers(1, from: scanner) { state.textMode = Int(max(0, min(7, n[0]))) }
    case .leading:
      if let n = Self.numbers(1, from: scanner) { state.leading = n[0] }
    case .textMatrix:
      guard let n = Self.numbers(6, from: scanner) else { return refuse() }
      lineMatrix = CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
    case .moveText, .moveTextAndLead:
      guard let n = Self.numbers(2, from: scanner) else { return refuse() }
      moveText(n[0], n[1])
      if action == .moveTextAndLead { state.leading = -n[1] }
    case .nextLine: moveText(0, -state.leading)
    case .showNextLine:
      moveText(0, -state.leading)
      showText(PDFValue.strings(from: scanner))
    default: showText(PDFValue.strings(from: scanner))
    }
  }

  private func moveText(_ x: CGFloat, _ y: CGFloat) {
    lineMatrix = CGAffineTransform(translationX: x, y: y).concatenating(lineMatrix)
  }

  /// Letters larger than any page, or placed miles away from it, can keep PDFKit busy forever, so pages that
  /// have them are turned away first.
  private func showText(_ strings: [CGPDFStringRef]) {
    let place = lineMatrix.concatenating(state.matrix)
    let scale = max(abs(place.a), abs(place.b), abs(place.c), abs(place.d))
    let size = scale * state.fontSize * (state.font?.scale ?? 1)
    guard size <= Limits.letterSize, max(abs(place.tx), abs(place.ty)) <= Limits.textOffset else { return refuse() }

    let bytes = strings.reduce(0) { $0 + CGPDFStringGetLength($1) }
    let count = bytes / (state.font?.bytesPerLetter ?? 1)
    // A ligature stands for two or three characters. A letter that stands for hundreds is a trap.
    let meant = count * max(1, (state.font?.longest ?? 1) - 8)
    characters += meant
    effort.addLetters(meant, size: size, on: space.bounds)
    if state.textMode >= 4 {
      effort.addClippingLetters(count, after: clippingLetters, size: size)
      clippingLetters += count
    }
    if let font = state.font, font.hasDrawnLetters { addDrawings(of: strings, in: font, at: place) }
    let isHidden = state.textMode == 3 || state.textMode == 7
    if !isHidden {
      let area = CGRect(x: place.tx, y: place.ty, width: CGFloat(count) * size, height: size)
      addPattern(state.textMode == 1 ? state.stroke : state.fill, over: area.intersection(state.clip))
    }
    guard !isOnlyCounting, count > 0, shapes.typed.count < Limits.shownCharacters else { return }
    order += 1
    shapes.typed.append(
      Typed(place: CGPoint(x: place.tx, y: place.ty), count: count, isHidden: isHidden, order: order))
  }

  private func readFont(_ scanner: CGPDFScannerRef) {
    var size: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &size) else { return }
    state.fontSize = abs(size)
    state.font = PDFValue.dictionary(resource: "Font", from: scanner).flatMap { font($0) }
  }

  // MARK: - Nested drawings and pictures

  private func drawObject(_ scanner: CGPDFScannerRef) {
    let parent = CGPDFScannerGetContentStream(scanner)
    guard let stream = PDFValue.stream(resource: "XObject", from: scanner),
      let entries = CGPDFStreamGetDictionary(stream)
    else { return }
    switch PDFValue.name("Subtype", in: entries) {
    case "Image": addPicture(stream, entries)
    case "Form": drawForm(stream, entries, inside: parent)
    default: break
    }
  }

  private func drawInlinePicture(_ scanner: CGPDFScannerRef) {
    var stream: CGPDFStreamRef?
    guard CGPDFScannerPopStream(scanner, &stream), let stream, let entries = CGPDFStreamGetDictionary(stream) else {
      return
    }
    addPicture(stream, entries)
  }

  private func drawForm(_ stream: CGPDFStreamRef, _ entries: CGPDFDictionaryRef, inside parent: CGPDFContentStreamRef) {
    let before = (state: state, clippingLetters: clippingLetters)
    defer { (state, clippingLetters) = before }
    if let n = PDFValue.numbers("Matrix", 6, in: entries) {
      state.matrix = CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
        .concatenating(state.matrix)
    }
    if let n = PDFValue.numbers("BBox", 4, in: entries) {
      let box = CGRect(x: min(n[0], n[2]), y: min(n[1], n[3]), width: abs(n[2] - n[0]), height: abs(n[3] - n[1]))
      clip(to: box.applying(state.matrix))
    }
    if PDFValue.dictionary("Group", in: entries) != nil { effort.addLayer(state.clip) }
    follow(stream, entries, inside: parent)
  }

  /// Reads a stream that is drawn in the middle of another one.
  private func follow(_ stream: CGPDFStreamRef, _ entries: CGPDFDictionaryRef, inside parent: CGPDFContentStreamRef) {
    nested += 1
    effort.addNestedDrawing()
    // A drawing can contain itself, and the system would follow it as far down as it goes.
    guard depth < Limits.nesting, nested <= Limits.nestedDrawings, !isPacked(entries) else { return refuse() }
    let before = (
      saved: saved, savedHere: savedHere, path: path, clipIsPending: clipIsPending, lineMatrix: lineMatrix
    )
    depth += 1
    savedHere = 0
    path = DrawnPath()
    clipIsPending = false
    defer {
      (saved, savedHere, path, clipIsPending, lineMatrix) = before
      depth -= 1
    }
    // Without resources of its own a drawing uses its parent's, which is where the lookup goes next.
    let resources = PDFValue.dictionary("Resources", in: entries) ?? entries
    let content = CGPDFContentStreamCreateWithStream(stream, resources, parent)
    defer { CGPDFContentStreamRelease(content) }
    read(content)
  }

  /// What it takes to draw a stream once that isn't part of the print itself. Returns the nanoseconds.
  func cost(
    of stream: CGPDFStreamRef, in parent: CGPDFContentStreamRef, matrix: CGAffineTransform? = nil, clip: CGRect? = nil,
    resources: CGPDFDictionaryRef? = nil
  ) -> Double {
    guard let entries = CGPDFStreamGetDictionary(stream), !stopped else { return 0 }
    let before = (state: state, isOnlyCounting: isOnlyCounting, clippingLetters: clippingLetters, spent: effort.spent)
    isOnlyCounting = true
    if let matrix { state.matrix = matrix }
    if let clip { state.clip = clip }
    state.fill = Colour()
    state.stroke = Colour()
    if let resources {
      // The letters of a font keep what they need with the font.
      let outer = CGPDFContentStreamCreateWithStream(stream, resources, parent)
      follow(stream, entries, inside: outer)
      CGPDFContentStreamRelease(outer)
    } else {
      follow(stream, entries, inside: parent)
    }
    (state, isOnlyCounting, clippingLetters) = (before.state, before.isOnlyCounting, before.clippingLetters)
    return effort.spent - before.spent
  }

  private func addPicture(_ stream: CGPDFStreamRef, _ entries: CGPDFDictionaryRef) {
    let area = CGRect(x: 0, y: 0, width: 1, height: 1).applying(state.matrix).intersection(state.clip)
    let isStraight = min(abs(state.matrix.a), abs(state.matrix.b)) < 0.001
    addUnpacking(of: stream, entries)
    effort.addPicture(area, isPlain: !state.clipIsRound && isStraight)
    guard !isOnlyCounting, !area.isNull, area.width > 1, area.height > 1 else { return }
    order += 1
    let letsThrough =
      state.isSeeThrough || ["SMask", "Mask", "ImageMask", "IM"].contains { PDFValue.holds($0, in: entries) }
    shapes.pictures.append(Shown(area: area, order: order, hidesWhatIsBelow: !letsThrough))
  }

  // MARK: - Painting

  private func clip(to area: CGRect) {
    let next = state.clip.intersection(area)
    state.clip = next.isNull ? .zero : next
  }

  private func paint(fill: Bool, stroke: Bool, closing: Bool = false) {
    if closing { path.close() }
    let parts = path.parts.filter { !$0.segments.isEmpty }
    path = DrawnPath()
    let area = parts.reduce(CGRect.null) { $0.union($1.bounds) }
    let isPlain = !state.isSeeThrough && !state.clipIsRound
    if fill {
      addOutline(parts)
      effort.addFill(area.intersection(state.clip), isPlain: isPlain)
      addPattern(state.fill, over: area.intersection(state.clip))
      if !isOnlyCounting { self.fill(parts) }
    }
    if stroke {
      let reach = min(state.lineWidth * scale, 2_000) / 2
      let covered = area.insetBy(dx: -reach, dy: -reach).intersection(state.clip)
      let stroke = Effort.Stroke(
        width: reach * 2, period: state.dash * scale, hasRoundEnds: state.lineEnds == 1, hasEnds: state.lineEnds != 0)
      effort.addOutline(parts, stroke: stroke, in: state.clip)
      if reach > 4 || !isPlain { effort.addFill(covered, isPlain: isPlain) }
      addPattern(state.stroke, over: covered)
      if !isOnlyCounting { for part in parts { self.stroke(part) } }
    }
    if clipIsPending {
      clipIsPending = false
      if !parts.allSatisfy(\.isBox) {
        state.clipIsRound = true
        addOutline(parts)
      }
      if parts.count == 2, Self.isWall(between: parts[0].bounds, and: parts[1].bounds), parts[1].roundShape != nil {
        let inside = parts[1].bounds.intersection(state.clip)
        state.ring = min(inside.width, inside.height) < 4 ? nil : Frame(rect: inside, shape: .rounded)
      }
      clip(to: area)
    }
  }

  private func addOutline(_ parts: [DrawnPath.Part]) {
    // Straight up and down boxes are filled without following their edges.
    if parts.allSatisfy(\.isBox) { return effort.add(Double(parts.count) * 200) }
    effort.addOutline(parts, in: state.clip)
  }

  private var scale: CGFloat {
    abs(state.matrix.a * state.matrix.d - state.matrix.b * state.matrix.c).squareRoot()
  }

  private func stroke(_ part: DrawnPath.Part) {
    let half = min(state.lineWidth * scale, 200) / 2
    if let shape = part.roundShape {
      add(Frame(rect: part.bounds.insetBy(dx: half, dy: half), shape: shape), to: \.frames)
      return
    }
    var slanted = CGRect.null
    for segment in part.segments {
      if segment.isLevel {
        let y = (segment.from.y + segment.to.y) / 2
        addLevel(segment.from.x, segment.to.x, y - half, y + half, isBroken: state.isDashed)
      } else if segment.isUpright {
        let x = (segment.from.x + segment.to.x) / 2
        addUpright(segment.from.y, segment.to.y, x - half, x + half, isBroken: state.isDashed)
      } else {
        slanted = slanted.union(segment.bounds)
      }
    }
    addDrawing(slanted)
  }

  private func fill(_ parts: [DrawnPath.Part]) {
    // A box with round corners and sides of several colours is painted whole, once for each colour.
    if let ring = state.ring, shapes.frames.last?.rect != ring.rect,
      parts.contains(where: { $0.bounds.insetBy(dx: -1, dy: -1).contains(ring.rect) })
    {
      // The clip is down to one of its sides by now.
      shapes.frames.append(ring)
    }
    let hollow = hollowShapes(parts)
    for (index, part) in parts.enumerated() where !hollow.contains(index) {
      let area = part.bounds
      let thin: CGFloat = 3.2
      if area.width <= thin, area.height <= thin, part.isBox || max(area.width, area.height) <= 2,
        (0.5...2).contains(area.width / max(area.height, 0.01))
      {
        if state.clip.contains(area.middle) { dots.append(area) }
      } else if !part.hasCurves, area.height <= thin, area.width >= area.height * 2 {
        addLevel(area.minX, area.maxX, area.minY, area.maxY)
      } else if !part.hasCurves, area.width <= thin, area.height >= area.width * 2 {
        addUpright(area.minY, area.maxY, area.minX, area.maxX)
      } else if part.isBox {
        add(Frame(rect: area, isShaded: true), to: \.fills)
      } else if part.roundShape == .rounded {
        add(Frame(rect: area, shape: .rounded, isShaded: true), to: \.fills)
      } else {
        addDrawing(area)
      }
    }
  }

  /// Browsers draw each dot of a dotted line as a square of its own. Those in a row make a level line, and those in a
  /// column an upright one.
  private func joinDots() {
    shapes.level += Lattice.dotted(dots.map { Rule(lo: $0.minX, hi: $0.maxX, near: $0.minY, far: $0.maxY) })
    shapes.upright += Lattice.dotted(dots.map { Rule(lo: $0.minY, hi: $0.maxY, near: $0.minX, far: $0.maxX) })
  }

  /// The outline of a box or a circle is often a large shape with a slightly smaller hole in it. Returns the
  /// parts that were used up this way.
  private func hollowShapes(_ parts: [DrawnPath.Part]) -> Set<Int> {
    guard parts.count > 1, parts.count <= 200 else { return [] }
    var hollow = Set<Int>()
    let shapes = parts.map { $0.isBox ? Frame.Shape.square : $0.roundShape }
    for (index, outer) in parts.enumerated() where shapes[index] != nil && !hollow.contains(index) {
      for (hole, inner) in parts.enumerated()
      where hole != index && shapes[hole] == shapes[index] && !hollow.contains(hole) {
        let a = outer.bounds
        let b = inner.bounds
        guard Self.isWall(between: a, and: b) else { continue }
        hollow.formUnion([index, hole])
        if let shape = shapes[index], shape != .square {
          add(Frame(rect: b, shape: shape), to: \.frames)
        } else {
          addLevel(a.minX, a.maxX, a.minY, b.minY)
          addLevel(a.minX, a.maxX, b.maxY, a.maxY)
          addUpright(a.minY, a.maxY, a.minX, b.minX)
          addUpright(a.minY, a.maxY, b.maxX, a.maxX)
        }
        break
      }
    }
    return hollow
  }

  /// Whether one shape lies in another with only as much between them as a line is thick.
  private static func isWall(between a: CGRect, and b: CGRect) -> Bool {
    [b.minX - a.minX, a.maxX - b.maxX, b.minY - a.minY, a.maxY - b.maxY].allSatisfy { $0 > 0.05 && $0 <= 4 }
  }

  private func addLevel(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat, isBroken: Bool = false) {
    let lo = max(min(x0, x1), state.clip.minX)
    let hi = min(max(x0, x1), state.clip.maxX)
    guard hi > lo, (y0 + y1) / 2 >= state.clip.minY, (y0 + y1) / 2 <= state.clip.maxY else { return }
    shapes.level.append(Rule(lo: lo, hi: hi, near: y0, far: y1, isBroken: isBroken))
  }

  private func addUpright(_ y0: CGFloat, _ y1: CGFloat, _ x0: CGFloat, _ x1: CGFloat, isBroken: Bool = false) {
    let lo = max(min(y0, y1), state.clip.minY)
    let hi = min(max(y0, y1), state.clip.maxY)
    guard hi > lo, (x0 + x1) / 2 >= state.clip.minX, (x0 + x1) / 2 <= state.clip.maxX else { return }
    shapes.upright.append(Rule(lo: lo, hi: hi, near: x0, far: x1, isBroken: isBroken))
  }

  private func add(_ frame: Frame, to list: WritableKeyPath<Shapes, [Frame]>) {
    var frame = frame
    frame.rect = frame.rect.intersection(state.clip)
    guard !frame.rect.isNull, frame.rect.width >= 4, frame.rect.height >= 4 else { return }
    shapes[keyPath: list].append(frame)
  }

  private func addDrawing(_ area: CGRect) {
    let shown = area.intersection(state.clip)
    if !shown.isNull, shown.width + shown.height > 2 { shapes.drawings.append(shown) }
  }
}
