import Foundation
import PDFKit

/// One page of the packet, with the marks made on it.
///
/// A page is measured the way it is seen: turned upright, in points, with (0, 0) at the bottom
/// left. Marks, the window and both kinds of export share those measurements.
public struct Page: Identifiable {
  public private(set) var id = UUID()
  public let size: CGSize
  public internal(set) var marks: [Mark] = []

  /// What other viewers show of this page, if the file crops it.
  let crop: CGRect?
  let isTurned: Bool
  private let content: PDFPage
  /// A `PDFPage` only refers weakly to its document and can't be drawn once that is gone.
  private let document: PDFDocument

  init?(_ content: PDFPage, in document: PDFDocument) {
    let box = content.bounds(for: .mediaBox)
    let sides = Limits.pageOffset
    guard content.pageRef != nil,
      [box.minX, box.minY, box.maxX, box.maxY].allSatisfy({ $0.isFinite && abs($0) <= sides }),
      (1...Limits.pageSide).contains(box.width), (1...Limits.pageSide).contains(box.height)
    else { return nil }

    let onItsSide = content.rotation % 180 != 0
    self.content = content
    self.document = document
    size = onItsSide ? CGSize(width: box.height, height: box.width) : box.size
    isTurned = content.rotation % 360 != 0
    let shown = content.bounds(for: .cropBox)
    crop = shown == box ? nil : Self.upright(shown, in: box, rotation: content.rotation)
  }

  public var hasBlackout: Bool { blackoutCount > 0 }
  public var blackoutCount: Int { marks.count(where: \.isBlackout) }

  /// The same page as a separate entry, for when one file is added more than once.
  func separate() -> Page {
    var page = self
    page.id = UUID()
    return page
  }

  /// Draws the page and then its marks. The window, the page strip and the exports all use this,
  /// so what is on screen is what leaves the app.
  public func draw(in context: CGContext) {
    context.saveGState()
    content.draw(with: .mediaBox, to: context)
    context.restoreGState()

    context.saveGState()
    context.clip(to: CGRect(origin: .zero, size: size))
    // Black goes on last so that nothing drawn later can show through it.
    for mark in marks where !mark.isBlackout { mark.draw(in: context) }
    for mark in marks where mark.isBlackout { mark.draw(in: context) }
    context.restoreGState()
  }

  private static func upright(_ rect: CGRect, in box: CGRect, rotation: Int) -> CGRect {
    let r = rect.offsetBy(dx: -box.minX, dy: -box.minY)
    switch ((rotation % 360) + 360) % 360 {
    case 90:
      return CGRect(x: r.minY, y: box.width - r.maxX, width: r.height, height: r.width)
    case 180:
      return CGRect(
        x: box.width - r.maxX, y: box.height - r.maxY, width: r.width, height: r.height)
    case 270:
      return CGRect(x: box.height - r.maxY, y: r.minX, width: r.height, height: r.width)
    default:
      return r
    }
  }
}
