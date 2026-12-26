import AppKit
import DeskKit
import MarginCore

/// How much fine detail there is in a part of a picture, and how much there would be if it were drawn at that size.
///
/// The measure is the sum of the squared steps from each pixel to the next but one, across and down, which is one point
/// on the screens of this Mac. Print that is drawn at its size has steep edges, and the same print drawn smaller and
/// enlarged has softer ones. With the steps from each pixel to the next it would call print soft that nobody can tell
/// from the best.
enum SeenDetail {
  /// The light green of a blank that waits.
  struct Wash: @unchecked Sendable {
    let place: CGRect
    let colours: CFArray
    let strength: CGFloat
  }

  static func energy(width: Int, height: Int, row: (Int) -> UnsafePointer<UInt8>) -> Double {
    guard width > 2, height > 2 else { return 0 }
    // The two rows above the one that is looked at, and that one.
    var rows = Array(repeating: [Int32](repeating: 0, count: width), count: 3)
    var sum = Int64(0)
    for number in 0..<height {
      rows.swapAt(0, 1)
      rows.swapAt(1, 2)
      let pixels = row(number)
      sum += rows[2].withUnsafeMutableBufferPointer { here in
        var steps = Int64(0)
        for x in 0..<width {
          let pixel = pixels + x * 4
          here[x] = (29 * Int32(pixel[0]) + 150 * Int32(pixel[1]) + 77 * Int32(pixel[2])) >> 8
        }
        for x in 2..<width {
          let step = here[x] - here[x - 2]
          steps += Int64(step * step)
        }
        return steps
      }
      guard number > 1 else { continue }
      sum += rows[2].withUnsafeBufferPointer { here in
        rows[0].withUnsafeBufferPointer { above in
          var steps = Int64(0)
          for x in 0..<width {
            let step = here[x] - above[x]
            steps += Int64(step * step)
          }
          return steps
        }
      }
    }
    return Double(sum) / Double(width * height)
  }

  static func energy(_ sight: Sight) -> Double {
    energy(width: sight.width, height: sight.height) { sight.row($0) }
  }

  /// A page with its washes and marks, drawn directly at a size.
  ///
  /// - Parameters:
  ///   - frame: Where all of the page lies, in pixels from the top left of the window.
  ///   - area: What of the window is wanted, measured like it.
  private static func paper(_ page: Page, _ washes: [Wash], frame: CGRect, area: CGRect) -> CGContext? {
    guard
      let context = CGContext(
        data: nil, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    context.setAllowsFontSmoothing(false)
    context.setShouldSubpixelPositionFonts(true)
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(origin: .zero, size: area.size))
    context.translateBy(x: frame.minX - area.minX, y: area.maxY - frame.maxY)
    context.scaleBy(x: frame.width / page.size.width, y: frame.height / page.size.height)
    context.saveGState()
    _ = page.drawSheet(in: context)
    context.restoreGState()
    for wash in washes {
      let place = CGRect(
        x: wash.place.minX * page.size.width, y: (1 - wash.place.maxY) * page.size.height,
        width: wash.place.width * page.size.width, height: wash.place.height * page.size.height)
      guard let shade = CGGradient(colorsSpace: nil, colors: wash.colours, locations: nil) else { continue }
      context.saveGState()
      context.clip(to: place)
      context.setAlpha(wash.strength)
      context.drawLinearGradient(
        shade, start: CGPoint(x: 0, y: place.maxY), end: CGPoint(x: 0, y: place.minY), options: [])
      context.restoreGState()
    }
    page.drawMarks(in: context)
    context.flush()
    return context
  }

  private static func energy(_ context: CGContext) -> Double {
    guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return 0 }
    return energy(width: context.width, height: context.height) { UnsafePointer(data + $0 * context.bytesPerRow) }
  }

  static func best(_ page: Page, _ washes: [Wash], frame: CGRect, area: CGRect) -> Double {
    paper(page, washes, frame: frame, area: area).map(energy) ?? 0
  }

  /// How sharp the measure calls a page that was drawn for a part of the size it is seen at, and enlarged.
  static func soft(_ page: Page, _ washes: [Wash], frame: CGRect, area: CGRect, drawnFor part: CGFloat) -> Double {
    func smaller(_ rect: CGRect) -> CGRect {
      CGRect(x: rect.minX * part, y: rect.minY * part, width: rect.width * part, height: rect.height * part)
    }
    let small = smaller(area).integral
    let best = best(page, washes, frame: frame, area: area)
    guard best > 0, let picture = paper(page, washes, frame: smaller(frame), area: small)?.makeImage(),
      let context = CGContext(
        data: nil, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return 0 }
    context.interpolationQuality = .low
    let whole = CGRect(
      x: small.minX / part - area.minX, y: area.maxY - small.maxY / part, width: small.width / part,
      height: small.height / part)
    context.draw(picture, in: whole)
    context.flush()
    return energy(context) / best
  }
}
