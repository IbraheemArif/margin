import CoreGraphics
import PDFKit

/// Finds every place on a page where a person is meant to write, from what is printed there.
public enum FormReader {
  public struct Options: Sendable {
    /// Blanks less certain than this are left out. With 0, everything that was considered comes back. That is how a
    /// click on an empty line can become a blank.
    public var minimumConfidence: Double
    /// Whether to read the words on a scan that has none of its own. Without them, blanks on scans are
    /// found but have no names. Nothing leaves the Mac either way.
    public var recognizesText: Bool
    /// Whether to look at scans at all. They take about a second each, so an app leaves them until someone asks.
    public var readsScans: Bool
    /// Languages to expect on scans, such as `de-DE`. Empty means work it out from the page.
    public var languages: [String]

    public init(
      minimumConfidence: Double = 0.5, recognizesText: Bool = true, readsScans: Bool = true, languages: [String] = []
    ) {
      self.minimumConfidence = minimumConfidence
      self.recognizesText = recognizesText
      self.readsScans = readsScans
      self.languages = languages
    }
  }

  /// What was found on one page.
  public struct Reading: Sendable, Equatable {
    /// In reading order.
    public var blanks: [Blank]
    /// How much the page as a whole is there to be filled in, from 0 to 1. Worked out from everything on it, also from
    /// blanks too unsure to be in the list, but not from places that only might be there to be signed. It says nothing
    /// about any single blank.
    public var formLikelihood: Double
    /// Whether it was a picture of a page, which takes a hundred times as long to read as a drawn one.
    public var isScan: Bool

    public init(blanks: [Blank], formLikelihood: Double, isScan: Bool = false) {
      self.blanks = blanks
      self.formLikelihood = formLikelihood
      self.isScan = isScan
    }

    /// Whether an app may say by itself that this page can be filled in: at least three blanks are as good as certain.
    /// Places to sign don't count, because a contract is no form.
    public var canBeFilledIn: Bool { blanks.count { $0.kind != .signature && $0.confidence >= 0.95 } >= 3 }

    /// The places to sign that an app may point out by itself, without being asked.
    public var placesToSign: [Blank] { blanks.filter { $0.kind == .signature && $0.confidence >= 0.9 } }
  }

  /// The blanks on a page, in reading order. The same as ``read(_:options:)`` without the rest.
  public static func blanks(on page: PDFPage, options: Options = Options()) async throws -> [Blank] {
    try await read(page, options: options).blanks
  }

  /// Finds the blanks on a page and says how sure it is, of each of them and of the page.
  ///
  /// This takes a moment, for a scan about a second. Nothing else may use the page's `PDFDocument` at the same time.
  /// The work is done on a thread of its own and not on those that Swift runs tasks on, so any number of pages can be
  /// asked for at once. A few are read at the same time and the others wait for their turn.
  ///
  /// Once the task is cancelled, this throws `CancellationError`.
  public static func read(_ page: PDFPage, options: Options = Options()) async throws -> Reading {
    let carried = Carried(page: page)
    return try await ReadingQueue.run { isCancelled in
      try readHere(carried.page, options: options, isCancelled: isCancelled)
    }
  }

  /// Nobody else has the page while it is read, because whoever asked waits for the answer.
  private struct Carried: @unchecked Sendable {
    let page: PDFPage
  }

  /// The same on the thread it is called from. Only for threads that no task runs on: Vision does part of its work on
  /// those, and when every one of them waits for a scan, none ever comes back.
  ///
  /// - Parameter isCancelled: Asked again and again while working, sometimes from another thread.
  package static func readHere(
    _ page: PDFPage, options: Options = Options(), isCancelled: @escaping @Sendable () -> Bool = { false }
  ) throws -> Reading {
    let (finder, space) = try search(page, options: options, isCancelled: isCancelled)
    let sure = finder.candidates.filter { $0.sureness.share >= options.minimumConfidence }
    let places = ReadingOrder.order(
      sure.map { .init(rect: $0.rect, extent: $0.extent) }, walls: finder.partingWalls)
    let signers = finder.signers(at: sure)
    return Reading(
      blanks: places.enumerated().map { place, index in
        var blank = Blank(sure[index], order: place, in: space)
        blank.signer = signers[index]
        return blank
      },
      formLikelihood: finder.formLikelihood, isScan: finder.isScan)
  }

  /// The words as they were read, joined to phrases.
  package static func phrases(
    on page: PDFPage
  ) throws -> [(text: String, rect: CGRect, baseline: CGFloat, isRunning: Bool)] {
    let (finder, _) = try search(page, options: Options(), isCancelled: { false })
    return finder.phrases.map { ($0.text, $0.rect, $0.baseline, $0.isRunning) }
  }

  /// The closed shapes on a page with the words in them, for those who write the rules.
  package static func boxes(on page: PDFPage) throws -> [(rect: CGRect, table: Int?, isClear: Bool, words: String)] {
    let (finder, _) = try search(page, options: Options(), isCancelled: { false })
    return try finder.boxes().map { ($0.rect, $0.group, $0.isClear, $0.words.map(\.text).joined(separator: " ")) }
  }

  /// Everything that was considered on a page and the reasons for and against it, for those who write the rules.
  package static func reasons(on page: PDFPage) throws -> [(blank: Blank, reasons: String)] {
    let (finder, space) = try search(page, options: Options(), isCancelled: { false })
    return finder.candidates.sorted { ($0.rect.maxY, -$0.rect.minX) > ($1.rect.maxY, -$1.rect.minX) }
      .map { (Blank($0, order: 0, in: space), $0.sureness.text) }
  }

  /// Whether what has to be read on a page is in its pictures, and no program has put the words there yet.
  package static func isUnreadScan(_ page: PDFPage) -> Bool {
    guard let content = page.pageRef, let space = try? PageSpace(page) else { return false }
    let watch = Watch(isCancelled: { false })
    guard let shapes = try? DrawingReader.shapes(on: content, in: space, watch: watch) else { return false }
    var kind = PageKind(shapes, on: space.bounds)
    guard kind.hasBackdrop, let look = try? Picture(content, in: space, pixelsPerPoint: 1.5),
      let letters = try? LetterReader.read(page, in: space, watch: watch)
    else { return false }
    kind.compare(look, with: letters, and: shapes)
    return kind.isScan && !kind.hasHiddenWords
  }

  private static func search(
    _ page: PDFPage, options: Options, isCancelled: @escaping @Sendable () -> Bool
  ) throws -> (finder: BlankFinder, space: PageSpace) {
    // A page made from a photo has no drawing instructions of its own until it has been saved once.
    let saved = page.pageRef == nil ? page.dataRepresentation.flatMap(PDFDocument.init(data:)) : nil
    let page = saved?.page(at: 0) ?? page
    guard let content = page.pageRef else { throw FormReadingError.unusablePage }
    defer { withExtendedLifetime(saved) {} }
    let watch = Watch(isCancelled: isCancelled)
    let space = try PageSpace(page)
    try watch.check()
    // This also turns away pages the system would never finish with, so it has to come before everything else.
    let shapes = try DrawingReader.shapes(on: content, in: space, watch: watch)
    var kind = PageKind(shapes, on: space.bounds)
    if kind.hasBackdrop {
      let look = try Picture(content, in: space, pixelsPerPoint: 1.5)
      kind.compare(look, with: try LetterReader.read(page, in: space, watch: watch), and: shapes)
      if kind.isScan, !options.readsScans { throw FormReadingError.isScan }
      if kind.isScan { return try searchScan(page, content, space, look, kind, options, watch) }
    }
    return (try searchPrint(page, content, space, shapes, kind, options, watch), space)
  }

  /// A page with lines and letters of its own.
  private static func searchPrint(
    _ page: PDFPage, _ content: CGPDFPage, _ space: PageSpace, _ found: Shapes, _ kind: PageKind, _ options: Options,
    _ watch: Watch
  ) throws -> BlankFinder {
    var (shapes, kind) = (found, kind)
    var picture = try Picture(content, in: space)
    if kind.hasBackdrop {
      // What lies behind the whole page is in nobody's way.
      shapes.pictures = []
      picture = picture.overBackdrop()
    }
    try watch.check()
    let letters = try LetterReader.read(page, in: space, watch: watch)
    var text = PageText(letters, picture: picture)
    // Some programs turn every letter into a drawing. The words are then only there to be seen.
    if options.recognizesText, shapes.drawings.count > 40, text.characterCount * 2 < shapes.drawings.count {
      kind.compare(picture, with: letters, and: shapes)
      if kind.lacksWords {
        text = text.filled(with: try TextRecognizer.read(picture, languages: options.languages, watch: watch))
      }
    }
    try watch.check()
    return try find(space, text, shapes, picture, isScan: false, on: page, watch: watch)
  }

  /// A page that is only a picture of one, perhaps crooked, perhaps with something typed on top.
  private static func searchScan(
    _ page: PDFPage, _ content: CGPDFPage, _ upright: PageSpace, _ small: Picture, _ kind: PageKind, _ options: Options,
    _ watch: Watch
  ) throws -> (finder: BlankFinder, space: PageSpace) {
    let angle = try ScanReader.angle(of: small, watch: watch)
    let space = angle == 0 ? upright : upright.turned(by: -angle)
    var shapes = try DrawingReader.shapes(on: content, in: space, watch: watch)
    let sharp = try Picture(content, in: space, paper: ScanReader.paper(of: small))
    try watch.check()
    var text = try PageText(page, in: space, picture: sharp, watch: watch)
    if kind.lacksWords || text.characterCount < 8, options.recognizesText {
      let read = try TextRecognizer.read(sharp, languages: options.languages, watch: watch)
      // What the page has typed itself is right. What some program once read here may not be.
      text = kind.hasHiddenWords ? read.filled(with: text) : text.filled(with: read)
    }

    let even = ScanReader.evened(sharp)
    let picture = even.smoothed()
    let seen = try ScanReader.shapes(in: even, watch: watch)
    let (squares, panels) = try ScanReader.tinted(in: even, watch: watch)
    let frames = try ScanReader.outlined(in: even, watch: watch) + squares
    text.removeCombs(lines: seen.level, walls: seen.upright)
    shapes.level += text.withoutLetters(seen.level) { $0.levelRect() }
    shapes.upright += text.withoutLetters(seen.upright) {
      CGRect(x: $0.near, y: $0.lo, width: $0.thickness, height: $0.length)
    }
    shapes.frames += frames
    shapes.fills += try panels + ScanReader.bands(in: even, watch: watch)
    // A box has two straight walls. An O has none and a D only one.
    let walls = Bands(seen.upright) { CGRect(x: $0.near, y: $0.lo, width: $0.thickness, height: $0.length) }
    func isBox(_ rect: CGRect, in word: Word) -> Bool {
      picture.isApart(rect) && !word.isRound(at: rect)
        || [rect.minX - 2, rect.maxX].allSatisfy { x in
          walls.touching(CGRect(x: x, y: rect.midY, width: 2, height: 0)).contains { $0.length > rect.height * 0.9 }
        }
    }
    text.remove(lines: shapes.level, boxes: frames.map(\.rect), isBox: isBox)
    let finder = try find(space, text, shapes, picture, isScan: true, on: page, watch: watch)

    // Some names of blanks get lost among everything else on the page. Now it is known where they have to be.
    let unread = options.recognizesText ? finder.unreadPlaces() : []
    guard !unread.isEmpty else { return (finder, space) }
    var more = try TextRecognizer.read(sharp, in: unread, languages: options.languages, watch: watch)
    more.removeCombs(lines: seen.level, walls: seen.upright)
    more.remove(lines: shapes.level, boxes: frames.map(\.rect), isBox: isBox)
    guard !more.words.isEmpty else { return (finder, space) }
    // What looked like short lines may have been the letters of these words.
    shapes.level = more.withoutLetters(shapes.level) { $0.levelRect() }
    return (try find(space, text.filled(with: more), shapes, picture, isScan: true, on: page, watch: watch), space)
  }

  private static func find(
    _ space: PageSpace, _ text: PageText, _ shapes: Shapes, _ picture: Picture, isScan: Bool, on page: PDFPage,
    watch: Watch
  ) throws -> BlankFinder {
    let (fields, covered) = PageField.read(page, in: space)
    var finder = try BlankFinder(
      page: space.bounds, text: text, shapes: shapes, picture: picture, isScan: isScan, covered: covered, watch: watch)
    try finder.run(fields: fields)
    return finder
  }
}

extension Blank {
  /// Turns a finding back into page points.
  init(_ found: Candidate, order: Int, in space: PageSpace) {
    let angle = space.angle
    let quarter = (angle / (.pi / 2)).rounded()
    // The area is turned straight about its own middle, so it stays a plain rectangle.
    func straight(_ rect: CGRect) -> CGRect {
      let middle = rect.middle.applying(space.toPage)
      let isOnItsSide = Int(quarter) % 2 != 0
      let size = isOnItsSide ? CGSize(width: rect.height, height: rect.width) : rect.size
      return CGRect(
        x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
    }
    self.init(
      order: order, kind: found.kind, rect: straight(found.rect), angle: angle,
      baselines: found.lines.map { line in
        let climb = line.slope * (line.hi - line.lo) / 2
        return Baseline(
          start: CGPoint(x: line.lo, y: line.y - climb).applying(space.toPage),
          end: CGPoint(x: line.hi, y: line.y + climb).applying(space.toPage))
      },
      isRuled: found.isRuled, groups: found.groups.map { $0.map(straight) }, textSize: found.size,
      label: found.label?.text,
      labelSide: found.label?.side, purpose: found.purpose, confidence: found.sureness.share,
      evidence: found.evidence, field: found.field)
    isNewToSign = found.isNewToSign
  }
}
