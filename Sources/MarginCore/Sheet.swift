import CoreGraphics
import Foundation
import PDFKit

/// What a page shows before anything is marked on it: a page of a file or a picture, and how often
/// it was turned here.
struct Sheet: Equatable, Sendable {
  enum Content: Equatable, Sendable {
    case file(SourceFile, page: Int)
    case picture(PagePicture)

    static func == (a: Content, b: Content) -> Bool {
      switch (a, b) {
      case (.file(let a, let page), .file(let b, let other)): a === b && page == other
      case (.picture(let a), .picture(let b)): a === b || a.digest == b.digest
      default: false
      }
    }
  }

  /// The measurements of a page as its file wants it shown.
  struct Face: Equatable, Sendable {
    let size: CGSize
    /// What other viewers show of this page, if the file crops it.
    let crop: CGRect?
    /// From the file's own measurements, which can start anywhere and lie on their side.
    let fromFile: CGAffineTransform
  }

  private(set) var content: Content
  private let face: Face
  /// Turns made here, on top of what the file says.
  var turn = QuarterTurn.none
  /// The part that was kept when it was cropped here, measured on the whole page before any turn made here.
  var trim: CGRect?

  init(_ source: SourceFile, page: Int) {
    content = .file(source, page: page)
    face = source.faces[page]
  }

  /// `size` is the size of the page in points. The picture fills it.
  init(_ picture: PagePicture, size: CGSize) {
    content = .picture(picture)
    face = Face(size: size, crop: nil, fromFile: .identity)
  }

  /// The same page, drawn from another opening of its file.
  func drawn(from file: SourceFile) -> Sheet {
    guard case .file(_, let page) = content else { return self }
    var sheet = self
    sheet.content = .file(file, page: page)
    return sheet
  }

  /// Upright, before any turn made here.
  private var kept: CGRect { trim ?? CGRect(origin: .zero, size: face.size) }
  /// The same page without the turns and the crop that were made here.
  var whole: Sheet {
    var sheet = self
    (sheet.turn, sheet.trim) = (.none, nil)
    return sheet
  }

  /// From the whole page to what is seen of it.
  private var toSeen: CGAffineTransform {
    CGAffineTransform(translationX: -kept.minX, y: -kept.minY).concatenating(turn.transform(on: kept.size))
  }

  var size: CGSize { turn.size(kept.size) }
  var crop: CGRect? {
    // Whoever crops a page here decides what others see of it.
    trim == nil ? face.crop?.applying(toSeen) : nil
  }
  var fromFile: CGAffineTransform { face.fromFile.concatenating(toSeen) }

  /// The same with only a part of it left, measured as it is seen now.
  func trimmed(to area: CGRect) -> Sheet {
    var sheet = self
    sheet.trim = area.applying(toSeen.inverted()).standardized.intersection(kept)
    return sheet
  }

  /// Returns false if the page couldn't be drawn, so that an export doesn't take it for an empty
  /// one.
  @discardableResult
  func draw(in context: CGContext) -> Bool {
    let (place, clip) = (context.ctm, context.boundingBoxOfClipPath)
    context.saveGState()
    defer { context.restoreGState() }
    if trim != nil { context.clip(to: CGRect(origin: .zero, size: size)) }
    context.concatenate(toSeen)
    switch content {
    case .file(let source, let index):
      // It throws for a remark that asks for something to be removed and has too few corners for its areas.
      let isDrawn = source.withLentPage(index) { $0.attempt { $0.draw(with: .mediaBox, to: context) } != nil } ?? false
      if !isDrawn {
        // PDFKit didn't get to put back what it had changed. The window still draws marks over this, and they belong
        // where they always are. How often PDFKit saved can't be asked, only whether the place is right again.
        for _ in 0..<8 where context.ctm != place || context.boundingBoxOfClipPath != clip { context.restoreGState() }
        context.saveGState()
      }
      return isDrawn
    case .picture(let picture):
      context.interpolationQuality = .high
      context.draw(picture.image, in: CGRect(origin: .zero, size: face.size))
      return true
    }
  }
}

extension Sheet.Face {
  init?(_ content: PDFPage) {
    let box = content.bounds(for: .mediaBox)
    let farthest = Limits.pageOffset
    guard content.pageRef != nil, content.rotation % 90 == 0,
      [box.minX, box.minY, box.maxX, box.maxY].allSatisfy({ $0.isFinite && abs($0) <= farthest }),
      Sheet.isUsable(box.size)
    else { return nil }

    let turn = QuarterTurn(content.rotation / 90)
    size = turn.size(box.size)
    fromFile = CGAffineTransform(translationX: -box.minX, y: -box.minY)
      .concatenating(turn.transform(on: box.size))
    let shown = content.bounds(for: .cropBox).intersection(box)
    // A crop that leaves nothing is a mistake in the file, and viewers show the whole page.
    crop =
      shown == box || shown.isNull || shown.width < 1 || shown.height < 1
      ? nil : shown.applying(fromFile)
  }
}

extension Sheet {
  static func isUsable(_ size: CGSize) -> Bool {
    (1...Limits.pageSide).contains(size.width) && (1...Limits.pageSide).contains(size.height)
  }
}
