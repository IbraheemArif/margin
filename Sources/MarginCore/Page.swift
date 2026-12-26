import CoreGraphics
import Foundation
import PDFKit

/// One page of the packet, with the marks made on it.
///
/// A page is measured the way it is seen: turned upright, in points, with (0, 0) at the bottom
/// left. Marks, the window and both kinds of export share those measurements.
///
/// It is a plain value and can be drawn on any thread, by several at once.
public struct Page: Identifiable, Sendable {
  public let id: UUID
  var sheet: Sheet
  /// What the page was before a picture took its place.
  var original: Sheet?
  /// In the order they were made, which is the order they are drawn in, except that black areas
  /// always come last.
  public private(set) var marks: [Mark] = []
  /// Marks on what was cut off when the page was cropped. Nobody sees them and no copy has them, but they are kept:
  /// whoever shows the whole page again gets them back, and above all the black ones.
  public private(set) var cutOff: [Mark] = []
  /// Both kinds in the order they were made. All are measured on the page as it is seen, so those that are cut off lie
  /// beside it. They are moved and turned together, and where a mark lies says which kind it is.
  var everyMark: [Mark] = [] { didSet { partMarks() } }
  /// Its page number and the watermark, if it has them. They come from `Packet.labels`, are no marks of the page, and
  /// lie under all of them. See `PageLabels`.
  public internal(set) var number: Mark?
  public internal(set) var watermark: Mark?
  /// Taken out of the packet, but still in its place in `Packet.everyPage`.
  var isHeld = false
  /// Deleted. It is only remembered, so that undo can bring it back, and so that it doesn't come back by itself when
  /// the work is opened again on the file that still has it.
  var isGone = false

  /// Whether it is among the pages that are sent.
  var isSent: Bool { !isHeld && !isGone }

  init(_ sheet: Sheet, id: UUID = UUID()) {
    self.id = id
    self.sheet = sheet
  }

  public var size: CGSize { sheet.size }
  /// What other viewers show of this page, if its file crops it. Here the whole page is seen.
  public var crop: CGRect? { sheet.crop }
  /// Whether a part of it was cut off here. That part is never in a copy.
  public var isTrimmed: Bool { sheet.trim != nil }
  /// Whether something that its file has at a place can be seen, or was cut off.
  public func shows(_ area: CGRect) -> Bool {
    !isTrimmed || CGRect(origin: .zero, size: size).contains(CGPoint(x: area.midX, y: area.midY))
  }
  /// How often it was turned here, clockwise, on top of what its file says.
  public var turn: QuarterTurn { sheet.turn }

  /// Whether everything that can be seen on it is letters of its file, beside rules, what lies under or over them, and the
  /// paper. Whatever else was put on it can be handwriting. See `OnlyPrint`.
  var isPrint: Bool {
    guard watermark == nil, marks.allSatisfy(\.leavesPrint), let (file, index) = source else { return false }
    return file.withLentPage(index) { lent in
      let hasLetters = (lent.page.string ?? "").contains { $0.isLetter || $0.isNumber }
      return hasLetters && lent.attempt(OnlyPrint.isAll) ?? false
    } ?? false
  }

  /// The file it comes from and its place in it, unless it is a picture.
  public var source: (file: SourceFile, index: Int)? {
    if case .file(let file, let index) = sheet.content { (file, index) } else { nil }
  }

  public var picture: PagePicture? {
    if case .picture(let picture) = sheet.content { picture } else { nil }
  }

  /// The page as PDFKit has it, for whoever reads what is on it: without the marks, and measured the way `fromFile`
  /// expects. A picture is put on a page of its own for that, which takes a moment for a large one. Like a page that a
  /// file lends out, it must not be kept, changed or handed to another thread. Nil if there is no such page.
  public func withContent<Result>(_ work: (PDFPage) throws -> Result) rethrows -> Result? {
    switch sheet.content {
    case .file(let file, let index): return try file.withPage(index, work)
    case .picture(let picture):
      let paper = NSMutableData()
      var box = CGRect(origin: .zero, size: sheet.whole.size)
      guard let consumer = CGDataConsumer(data: paper), let context = CGContext(consumer: consumer, mediaBox: &box, nil)
      else { return nil }
      context.beginPDFPage(nil)
      context.draw(picture.image, in: box)
      context.endPDFPage()
      context.closePDF()
      let document = PDFDocument(data: paper as Data)
      return try withExtendedLifetime(document) { try document?.page(at: 0).map(work) }
    }
  }

  /// What it shows without the turns and the crop that were made here. As long as this is the same, whatever was read by
  /// `withContent` is true.
  public var content: Look { Look(sheet.whole) }

  /// What it shows before anything is marked on it. Two pages with the same one look the same, so
  /// whoever keeps pictures of pages knows when a picture is out of date.
  public var look: Look { Look(sheet) }

  public struct Look: Hashable, Sendable {
    private enum Content: Hashable, Sendable {
      case file(ObjectIdentifier, page: Int)
      case picture(ContentDigest)
    }

    private let content: Content
    private let size: CGSize
    private let turn: QuarterTurn
    private let trim: CGRect?

    fileprivate init(_ sheet: Sheet) {
      switch sheet.content {
      case .file(let file, let page): content = .file(ObjectIdentifier(file), page: page)
      case .picture(let picture): content = .picture(picture.digest)
      }
      size = sheet.size
      turn = sheet.turn
      trim = sheet.trim
    }

    public static func == (a: Look, b: Look) -> Bool {
      a.content == b.content && a.size == b.size && a.turn == b.turn && a.trim == b.trim
    }

    public func hash(into hasher: inout Hasher) {
      hasher.combine(content)
      hasher.combine(turn)
    }
  }

  /// Whether it shows a picture that took the place of something else.
  public var hasOriginal: Bool { original != nil }

  /// The page as it was laid straight, lying as it did then and without anything on it. Nil if it wasn't, or if it was
  /// cropped in between, when nobody can say any more what the picture shows of it.
  public var beforeStraightening: Page? {
    guard var before = original else { return nil }
    // Both were turned together since then.
    before.turn = before.turn + -sheet.turn
    return before.size == sheet.whole.size ? Page(before, id: id) : nil
  }

  /// From the coordinates PDFKit uses for this page, such as those of its text and its fields, to
  /// the ones used here.
  public var fromFile: CGAffineTransform { sheet.fromFile }

  /// Whether some marks may lie on a part that can't be seen.
  var mayHaveCutOff: Bool { isTrimmed || original?.trim != nil || !cutOff.isEmpty }

  private mutating func partMarks() {
    // Nearly always. Looking at each mark would only cost time with every stroke.
    guard mayHaveCutOff else { return marks = everyMark }
    let size = size
    (marks, cutOff) = (everyMark.filter { $0.touches(size) }, everyMark.filter { !$0.touches(size) })
  }

  /// Puts marks back as they were kept. A straightened page may have lost the one it was made from, and then only this
  /// says that some are cut off.
  mutating func restore(_ all: [Mark], areCutOff: Bool) {
    if areCutOff { cutOff = all }
    everyMark = all
  }

  public var hasBlackout: Bool { marks.contains(where: \.isBlackout) }
  /// Whether it goes into a copy as a picture even if the others don't, because something is gone from it that a file
  /// would only hide: what was cropped, or what was there before it was whited out.
  public var isPictureInCopy: Bool { isTrimmed || marks.contains { $0.cover != nil } }
  public var blackoutCount: Int { marks.count(where: \.isBlackout) }

  // MARK: Finding marks

  public subscript(mark: Mark.ID) -> Mark? { marks.first { $0.id == mark } }

  /// Marks as they lie on each other, with the topmost last.
  public var layers: [Mark] { marks.filter { !$0.isBlackout } + marks.filter(\.isBlackout) }

  /// Everything that is drawn on the page: the watermark and the number first, so that nothing on the page is under
  /// them, and black areas cover them as well.
  public var drawn: [Mark] { [watermark, number].compactMap(\.self) + layers }

  /// Which of the two is at `point`: the number anywhere on it, the watermark only near its middle, so that what is
  /// under it can still be reached.
  public func label(at point: CGPoint, within tolerance: CGFloat = 5) -> PageLabels.Kind? {
    if let number, number.frame.insetBy(dx: -tolerance, dy: -tolerance).contains(point) { return .numbers }
    guard let watermark else { return nil }
    let frame = watermark.frame
    let middle = CGRect(x: frame.midX - 40, y: frame.midY - 30, width: 80, height: 60)
    return middle.insetBy(dx: -tolerance, dy: -tolerance).contains(point) ? .watermark : nil
  }

  /// The mark that a click at `point` means: the topmost one right under it, or else the nearest
  /// one within `tolerance` points. Divide the tolerance by the zoom, so that it is as easy on a
  /// page that is shown small. Those that aren't wanted are looked through.
  public func mark(
    at point: CGPoint, within tolerance: CGFloat = 5, where isWanted: (Mark) -> Bool = { _ in true }
  ) -> Mark? {
    var nearest: (mark: Mark, distance: CGFloat)?
    for mark in layers.reversed() where !mark.isPlace && isWanted(mark) {
      // Most marks are nowhere near, and that is quicker to see from their frame.
      guard mark.frame.insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { continue }
      let distance = mark.distance(to: point)
      if distance == 0 { return mark }
      if distance <= tolerance, distance < nearest?.distance ?? .infinity {
        nearest = (mark, distance)
      }
    }
    return nearest?.mark
  }

  // MARK: Drawing

  /// Draws the page and then its marks. The window, the page strip and the exports all use this,
  /// so what is on screen is what leaves the app.
  ///
  /// Returns false if the page itself couldn't be drawn, which an export mustn't overlook.
  @discardableResult
  public func draw(in context: CGContext) -> Bool {
    let isDrawn = drawSheet(in: context)
    drawMarks(in: context)
    return isDrawn
  }

  /// Only the page, for a window that keeps a picture of it while marks are changed on top.
  @discardableResult
  public func drawSheet(in context: CGContext) -> Bool { sheet.draw(in: context) }

  /// Only the marks, without the ones that are being changed and are drawn by the window meanwhile.
  public func drawMarks(in context: CGContext, except changing: Set<Mark.ID> = []) {
    context.saveGState()
    context.clip(to: CGRect(origin: .zero, size: size))
    // Black goes on last so that nothing drawn later can show through it.
    for mark in drawn where !changing.contains(mark.id) { mark.draw(in: context) }
    context.restoreGState()
  }
}
