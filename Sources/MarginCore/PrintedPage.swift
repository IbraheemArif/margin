import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A page of a copy with something blacked out: one picture, and nothing from the original.
///
/// The order is what makes it safe. The page is drawn, the black is written over it, and only then
/// does anything look at the pixels: to choose a format, to make the file small, to find words.
/// Whatever was under the black can't have an effect on any of that, not even on the size of the
/// file.
struct PrintedPage {
  let image: CGImage
  /// In points. Of a cropped page it is only the part that others see.
  let size: CGSize
  /// Every black area as it came out, in points on this page.
  let black: [CGRect]
  /// Whether the format may blur things a little, as JPEG does.
  let isLossy: Bool
  private let heldBack: [String]

  init(_ page: Page, number: Int) throws {
    let shown = Self.shown(of: page)
    guard let sharpest = Self.pixelsPerPoint(for: shown.size) else {
      throw Problem.tooLargeToBlackOut(number)
    }
    size = shown.size
    heldBack = page.marks.compactMap { $0.blackout?.text }

    let bitmap = try Self.bitmap(of: page, shown: shown, pixelsPerPoint: sharpest, number)
    if let exact = FewColours.picture(of: bitmap.context, black: bitmap.black) {
      (image, black, isLossy) = (exact, bitmap.blackInPoints, false)
      return
    }
    // A photo or a scan. Its own grain is coarser than print, and drawing the page again costs less
    // than scaling a picture well.
    let rough = try Self.bitmap(
      of: page, shown: shown, pixelsPerPoint: min(sharpest, Limits.photoPixelsPerPoint), number)
    guard let photo = Self.photo(of: rough.context) else { throw Problem.pageFailed(number) }
    (image, black, isLossy) = (photo, rough.blackInPoints, true)
  }

  /// The part of a page that others see. What a file crops off isn't shown by other viewers, and
  /// nobody who blacks something out expects it to be sent along.
  static func shown(of page: Page) -> CGRect {
    page.crop ?? CGRect(origin: .zero, size: page.size)
  }

  /// As sharp as the limits allow, or nil if that isn't sharp enough to read.
  static func pixelsPerPoint(for size: CGSize) -> CGFloat? {
    let most = min(
      Limits.picturePixelsPerPoint, Limits.pictureSidePixels / max(size.width, size.height),
      (Limits.picturePagePixels / (size.width * size.height)).squareRoot())
    return most >= Limits.leastPicturePixelsPerPoint ? most : nil
  }

  // MARK: Drawing and blacking out

  /// Columns and rows of pixels, counted from the bottom left.
  struct PixelArea {
    let columns: Range<Int>
    let rows: Range<Int>
  }

  private struct Bitmap {
    let context: CGContext
    let scale: CGSize
    let black: [PixelArea]

    var blackInPoints: [CGRect] {
      black.map { area in
        CGRect(
          x: CGFloat(area.columns.lowerBound) / scale.width,
          y: CGFloat(area.rows.lowerBound) / scale.height,
          width: CGFloat(area.columns.count) / scale.width,
          height: CGFloat(area.rows.count) / scale.height)
      }
    }
  }

  private static func bitmap(
    of page: Page, shown: CGRect, pixelsPerPoint: CGFloat, _ number: Int
  ) throws -> Bitmap {
    // A hair less, so that 3300.0000001 doesn't become 3301.
    let width = Int(ceil(shown.width * pixelsPerPoint - 0.001))
    let height = Int(ceil(shown.height * pixelsPerPoint - 0.001))
    guard width > 0, height > 0,
      let bitmap = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw Problem.pageFailed(number) }
    let scale = CGSize(
      width: CGFloat(width) / shown.width, height: CGFloat(height) / shown.height)

    bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
    bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
    // Smoothing makes letters fatter for screens, and this picture may be printed.
    bitmap.setAllowsFontSmoothing(false)
    bitmap.scaleBy(x: scale.width, y: scale.height)
    bitmap.translateBy(x: -shown.minX, y: -shown.minY)
    guard page.draw(in: bitmap) else { throw Problem.pageFailed(number) }
    bitmap.flush()

    // The page decides what its drawing does to the context, so the black isn't left to drawing.
    // It is written over the finished pixels, where no clip, blend or soft edge can weaken it.
    guard let memory = bitmap.data else { throw Problem.pageFailed(number) }
    let black = page.marks.compactMap(\.blackout).map { blackout in
      touchedPixels(
        by: blackout.area.offsetBy(dx: -shown.minX, dy: -shown.minY), scale: scale, width: width,
        height: height)
    }.filter { !$0.columns.isEmpty && !$0.rows.isEmpty }
    for area in black {
      for row in area.rows {
        // Bitmap memory starts with the top row; the page is measured from the bottom.
        let start = (height - 1 - row) * bitmap.bytesPerRow + area.columns.lowerBound * 4
        memset(memory + start, 0, area.columns.count * 4)
      }
    }
    return Bitmap(context: bitmap, scale: scale, black: black)
  }

  /// Every pixel the mark touches, however slightly, and one more on each side: the edges of
  /// letters are softened into the pixels next to them.
  private static func touchedPixels(
    by rect: CGRect, scale: CGSize, width: Int, height: Int
  ) -> PixelArea {
    func span(_ low: CGFloat, _ high: CGFloat, limit: Int) -> Range<Int> {
      // Clamped before the conversion, which would trap on a number too large for Int.
      let edge = CGFloat(limit)
      let first = Int(min(max(low.rounded(.down) - 1, 0), edge))
      let last = Int(min(max(high.rounded(.up) + 1, 0), edge))
      return first..<max(first, last)
    }
    return PixelArea(
      columns: span(rect.minX * scale.width, rect.maxX * scale.width, limit: width),
      rows: span(rect.minY * scale.height, rect.maxY * scale.height, limit: height))
  }

  // MARK: Photos

  private static func photo(of bitmap: CGContext) -> CGImage? {
    guard var picture = bitmap.makeImage() else { return nil }
    let isGrey = isGrey(bitmap)
    if isGrey {
      guard
        let grey = CGContext(
          data: nil, width: bitmap.width, height: bitmap.height, bitsPerComponent: 8,
          bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return nil }
      grey.draw(picture, in: CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
      guard let drawn = grey.makeImage() else { return nil }
      picture = drawn
    }
    let data = NSMutableData()
    guard
      let target = CGImageDestinationCreateWithData(
        data, UTType.jpeg.identifier as CFString, 1, nil)
    else { return nil }
    // A grey page is nearly always a scan of print, which stays easy to read. Skies and faces show
    // more of what is lost.
    CGImageDestinationAddImage(
      target, picture,
      [kCGImageDestinationLossyCompressionQuality: isGrey ? 0.32 : 0.5] as CFDictionary)
    guard CGImageDestinationFinalize(target), let provider = CGDataProvider(data: data) else {
      return nil
    }
    return CGImage(
      jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true,
      intent: .defaultIntent)
  }

  /// Whether no colour can be seen anywhere. Scanners leave a faint tint on grey.
  private static func isGrey(_ bitmap: CGContext) -> Bool {
    guard let memory = bitmap.data else { return false }
    let pixels = memory.assumingMemoryBound(to: UInt8.self)
    // Every third pixel of every third row is plenty for a photo of something coloured.
    for row in stride(from: 0, to: bitmap.height, by: 3) {
      let line = pixels + row * bitmap.bytesPerRow
      for column in stride(from: 0, to: bitmap.width * 4, by: 12) {
        let (red, green, blue) = (line[column], line[column + 1], line[column + 2])
        if max(red, green, blue) - min(red, green, blue) > 24 { return false }
      }
    }
    return true
  }

  // MARK: Words

  /// The words that may be written over this picture.
  ///
  /// None may touch the black. A reader only guesses where a word begins, and a word half under a
  /// black area is one nobody meant to send. Words that repeat a very short piece of what is held
  /// back, such as a single digit, are left out as well: they say nothing, but `LastLook` would
  /// have to stop the copy because of them.
  func searchable(_ words: [FoundWord]) -> [FoundWord] {
    let page = CGRect(origin: .zero, size: size)
    let short = heldBack.map(HeldText.init).filter(\.isShort)
    return words.prefix(Limits.wordsPerPage).compactMap { word in
      let text = String(
        word.text.prefix(Limits.wordLength).unicodeScalars.map { scalar in
          scalar.properties.generalCategory == .control ? " " : Character(scalar)
        }
      ).trimmingCharacters(in: .whitespaces)
      let area = word.area.standardized
      guard !text.isEmpty, [area.minX, area.minY, area.maxX, area.maxY].allSatisfy(\.isFinite),
        area.width > 0, area.height > 0, page.contains(area),
        !black.contains(where: { $0.insetBy(dx: -0.5, dy: -0.5).intersects(area) }),
        !short.contains(where: { $0.isFound(in: text) })
      else { return nil }
      return FoundWord(text, in: area)
    }
  }
}
