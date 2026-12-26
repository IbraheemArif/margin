import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

/// Made-up documents that are hard to zoom: scanned pages, a large photo and a plan with very many lines.
enum ZoomPapers {
  static func pdf(_ count: Int, size: CGSize = CGSize(width: 612, height: 792), _ draw: (CGContext, Int) -> Void)
    -> Data
  {
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { return Data() }
    for number in 1...count {
      context.beginPDFPage(nil)
      autoreleasepool { draw(context, number) }
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  /// Pages that are only pictures, 2550 by 3300 pixels each, as a scanner makes them at 300 dots an inch, with its grain.
  static func scan(_ pages: Int) -> Data {
    pdf(pages) { context, number in
      guard let picture = scanned(number) else { return }
      context.draw(picture, in: CGRect(x: 0, y: 0, width: 612, height: 792))
    }
  }

  private static func scanned(_ number: Int) -> CGImage? {
    let (width, height) = (2_550, 3_300)
    guard
      let bitmap = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    bitmap.setFillColor(CGColor(gray: 0.96, alpha: 1))
    bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
    bitmap.scaleBy(x: CGFloat(width) / 612, y: CGFloat(height) / 792)
    let words = "the tenant agrees to pay the sum that was agreed on the first day of each month and to keep the rooms "
    let font = NSFont(name: "Baskerville", size: 11) ?? .systemFont(ofSize: 11)
    let text = NSAttributedString(
      string: "Page \(number). " + String(repeating: words, count: 34),
      attributes: [.font: font, .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0.12, alpha: 1)])
    let setter = CTFramesetterCreateWithAttributedString(text)
    let path = CGPath(rect: CGRect(x: 72, y: 72, width: 468, height: 648), transform: nil)
    CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), path, nil), bitmap)
    // The grain of the glass, which is what makes such files large.
    if let pixels = bitmap.data?.bindMemory(to: UInt8.self, capacity: width * height) {
      var seed = UInt32(truncatingIfNeeded: number &* 2_654_435_761)
      for index in 0..<(width * height) {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        let grain = Int(seed >> 28) - 8
        pixels[index] = UInt8(clamping: Int(pixels[index]) + grain)
      }
    }
    return bitmap.makeImage().flatMap { jpeg($0, quality: 0.6) }
  }

  /// A page that a photo of twelve million pixels fills.
  static func photo() -> Data {
    pdf(1, size: CGSize(width: 792, height: 594)) { context, _ in
      let (width, height) = (4_000, 3_000)
      guard
        let bitmap = CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
        let pixels = bitmap.data?.bindMemory(to: UInt8.self, capacity: width * height * 4)
      else { return }
      var seed: UInt32 = 7
      for y in 0..<height {
        for x in 0..<width {
          seed = seed &* 1_664_525 &+ 1_013_904_223
          let grain = Int(seed >> 27) - 16
          let place = (y * width + x) * 4
          // Hills under a sky, with the grain of a sensor.
          let hill = sin(Double(x) / 310) * 280 + sin(Double(x) / 97) * 60 + 1_500
          let isSky = Double(y) > hill
          pixels[place] = UInt8(clamping: (isSky ? 120 + y / 40 : 60 + x / 80) + grain)
          pixels[place + 1] = UInt8(clamping: (isSky ? 160 + y / 50 : 110 + y / 30) + grain)
          pixels[place + 2] = UInt8(clamping: (isSky ? 220 : 70) + grain)
        }
      }
      if let picture = bitmap.makeImage().flatMap({ jpeg($0, quality: 0.85) }) {
        context.draw(picture, in: CGRect(x: 0, y: 0, width: 792, height: 594))
      }
    }
  }

  /// A plan as an architect's program writes it: `lines` thin strokes on one wide page.
  static func plan(lines: Int) -> Data {
    pdf(1, size: CGSize(width: 1_224, height: 792)) { context, _ in
      context.setLineWidth(0.25)
      context.setStrokeColor(CGColor(gray: 0.15, alpha: 1))
      var seed: UInt32 = 11
      func next(_ most: CGFloat) -> CGFloat {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return CGFloat(seed >> 8) / CGFloat(1 << 24) * most
      }
      for number in 0..<lines {
        // Walls in a grid of rooms, and short strokes for what stands in them.
        let start = CGPoint(x: 36 + next(1_152), y: 36 + next(720))
        let length = number % 7 == 0 ? 40 + next(160) : 2 + next(14)
        let end = number % 2 == 0 ? CGPoint(x: start.x + length, y: start.y) : CGPoint(x: start.x, y: start.y + length)
        context.move(to: start)
        context.addLine(to: end)
        if number % 200 == 199 { context.strokePath() }
      }
      context.strokePath()
    }
  }

  /// The same picture as a camera or a scanner stores it, so that the file holds it that way.
  private static func jpeg(_ picture: CGImage, quality: Double) -> CGImage? {
    let data = NSMutableData()
    guard let writer = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
      return nil
    }
    CGImageDestinationAddImage(writer, picture, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(writer), let reader = CGImageSourceCreateWithData(data, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(reader, 0, nil)
  }
}
