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

  let content: Content
  private let face: Face
  /// Turns made here, on top of what the file says.
  var turn = QuarterTurn.none

  init(_ source: SourceFile, page: Int) {
    content = .file(source, page: page)
    face = source.faces[page]
  }

  /// `size` is the size of the page in points. The picture fills it.
  init(_ picture: PagePicture, size: CGSize) {
    content = .picture(picture)
    face = Face(size: size, crop: nil, fromFile: .identity)
  }

  var size: CGSize { turn.size(face.size) }
  var crop: CGRect? { face.crop?.applying(turn.transform(on: face.size)) }
  var fromFile: CGAffineTransform { face.fromFile.concatenating(turn.transform(on: face.size)) }

  /// Returns false if the page couldn't be drawn, so that an export doesn't take it for an empty
  /// one.
  @discardableResult
  func draw(in context: CGContext) -> Bool {
    context.saveGState()
    defer { context.restoreGState() }
    context.concatenate(turn.transform(on: face.size))
    switch content {
    case .file(let source, let index):
      return source.withPage(index) { $0.draw(with: .mediaBox, to: context) } != nil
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
