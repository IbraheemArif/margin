import CoreGraphics
import Foundation

/// Makes the PDF that leaves the app.
///
/// A copy is always a new file, drawn page by page. Nothing is ever taken out of the original,
/// because what a PDF editor takes out of a file tends to survive somewhere in it: bookmarks,
/// document details, attachments, earlier versions. Drawing starts with nothing instead.
///
/// There are two kinds of copy, and the pages decide which. If any of them has something blacked
/// out, every page becomes a picture. No caller can ask for the other kind.
public enum Export {
  public static func isPicturesOnly(_ pages: [Page]) -> Bool {
    pages.contains(where: \.hasBlackout)
  }

  /// Finishes the whole copy in memory or throws, so there is never half a file to leave behind.
  public static func data(for pages: [Page]) throws -> Data {
    guard !pages.isEmpty else { throw Problem.nothingToExport }
    let asPictures = isPicturesOnly(pages)
    if asPictures { try checkBlackout(pages) }

    let data = NSMutableData()
    guard let consumer = CGDataConsumer(data: data),
      let pdf = CGContext(consumer: consumer, mediaBox: nil, nil)
    else { throw Problem.copyFailed }

    for (index, page) in pages.enumerated() {
      try autoreleasepool {
        let picture = asPictures ? try picture(of: page, number: index + 1) : nil
        pdf.beginPDFPage(boxes(of: page))
        if let picture {
          pdf.draw(picture, in: CGRect(origin: .zero, size: page.size))
        } else {
          page.draw(in: pdf)
        }
        pdf.endPDFPage()
      }
    }
    pdf.closePDF()

    let copy = data as Data
    guard let provider = CGDataProvider(data: copy as CFData),
      CGPDFDocument(provider)?.numberOfPages == pages.count
    else { throw Problem.copyFailed }
    return copy
  }

  private static func boxes(of page: Page) -> CFDictionary {
    func box(_ rect: CGRect) -> Data { withUnsafeBytes(of: rect) { Data($0) } }
    var boxes = [kCGPDFContextMediaBox: box(CGRect(origin: .zero, size: page.size))]
    if let crop = page.crop, !crop.isEmpty { boxes[kCGPDFContextCropBox] = box(crop) }
    return boxes as CFDictionary
  }

  // MARK: Blacking out

  private static func checkBlackout(_ pages: [Page]) throws {
    guard pages.count <= Limits.blackoutPages else { throw Problem.tooManyPagesToBlackOut }
    for (index, page) in pages.enumerated() {
      guard !page.isTurned, page.crop == nil else {
        throw Problem.cannotBlackOutCroppedOrTurned(index + 1)
      }
      let (width, height) = pixels(of: page)
      guard width <= Limits.blackoutSidePixels, height <= Limits.blackoutSidePixels,
        width * height <= Limits.blackoutPagePixels
      else { throw Problem.tooLargeToBlackOut(index + 1) }
    }
  }

  private static func pixels(of page: Page) -> (width: Int, height: Int) {
    let scale = Limits.blackoutPixelsPerPoint
    return (Int(ceil(page.size.width * scale)), Int(ceil(page.size.height * scale)))
  }

  private static func picture(of page: Page, number: Int) throws -> CGImage {
    let (width, height) = pixels(of: page)
    guard
      let bitmap = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw Problem.pageFailed(number) }
    let scale = CGSize(
      width: CGFloat(width) / page.size.width, height: CGFloat(height) / page.size.height)

    bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
    bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
    bitmap.scaleBy(x: scale.width, y: scale.height)
    page.draw(in: bitmap)
    bitmap.flush()

    // The page decides what its drawing does to the context, so the black isn't left to drawing.
    // It is written over the finished pixels, where no clip, blend or soft edge can weaken it.
    guard let memory = bitmap.data else { throw Problem.pageFailed(number) }
    for case .blackout(let rect) in page.marks {
      let area = touchedPixels(by: rect, scale: scale, width: width, height: height)
      for row in area.rows {
        // Bitmap memory starts with the top row; the page is measured from the bottom.
        let start = (height - 1 - row) * bitmap.bytesPerRow + area.columns.lowerBound * 4
        memset(memory + start, 0, area.columns.count * 4)
      }
    }
    guard let picture = bitmap.makeImage() else { throw Problem.pageFailed(number) }
    return picture
  }

  /// Every pixel the mark touches, however slightly, and one more on each side: the edges of
  /// letters are softened into the pixels next to them.
  private static func touchedPixels(
    by rect: CGRect, scale: CGSize, width: Int, height: Int
  ) -> (columns: Range<Int>, rows: Range<Int>) {
    func span(_ low: CGFloat, _ high: CGFloat, limit: Int) -> Range<Int> {
      // Clamped before the conversion, which would trap on a number too large for Int.
      let edge = CGFloat(limit)
      let first = Int(min(max(low.rounded(.down) - 1, 0), edge))
      let last = Int(min(max(high.rounded(.up) + 1, 0), edge))
      return first..<max(first, last)
    }
    return (
      span(rect.minX * scale.width, rect.maxX * scale.width, limit: width),
      span(rect.minY * scale.height, rect.maxY * scale.height, limit: height)
    )
  }
}

extension Packet {
  /// Writes a finished copy, whole or not at all, and never over a file the pages came from.
  public func save(_ copy: Data, to destination: URL) throws {
    guard !sources.contains(where: { $0.isSameFile(as: destination) }) else {
      throw Problem.wouldReplaceSource
    }
    try copy.write(to: destination, options: .atomic)
  }
}
