import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// Why a page can't be laid straight, so that nobody is told that it is straight already.
enum NotStraightened: LocalizedError {
  /// It has no lines that say which way is straight.
  case noLines
  /// The Mac couldn't draw it.
  case notDrawn

  var errorDescription: String? {
    let words = Words.current.pages
    return switch self {
    case .noLines: words.hasNoLines
    case .notDrawn: words.notDrawn
    }
  }
}

/// Turns the picture of a page until its lines lie level.
enum Straightening {
  /// A page that leans less than this looks straight. In radians.
  static let least = 0.35 * Double.pi / 180
  /// Nobody lays a page into a scanner more crooked than this, and a line at such an angle is meant to be.
  static let most = 15 * Double.pi / 180

  /// How far the lines of a page rise to the right, in radians, or nil if that can't be said.
  ///
  /// The words tell it to a fraction of a degree. Then the page is summed up row by row at angles around that. Where
  /// it is right, rows full of ink and empty ones lie sharply beside each other.
  static func lean(of picture: CGImage, lines: [Double]) -> Double? {
    let lines = lines.filter { abs($0) < most }.sorted()
    guard lines.count >= 2, let ink = Ink(picture) else { return nil }
    var best = lines[lines.count / 2]
    var top = -Double.infinity
    let degree = Double.pi / 180
    for (step, count) in [(0.2, 6), (0.04, 6), (0.01, 5)] {
      let middle = best
      for number in -count...count {
        let angle = middle + Double(number) * step * degree
        let sharpness = ink.sharpness(at: angle)
        if sharpness > top { (top, best) = (sharpness, angle) }
      }
    }
    return abs(best) < most ? best : nil
  }

  /// The page with its lines level, as large as before.
  static func straight(_ page: Page, leaning lean: Double) throws -> StraightPage {
    let size = page.size
    // As good as a scanner that is set to fine, unless the page is very large.
    let scale = min(300 / 72, 4_400 / max(size.width, size.height))
    let (width, height) = (Int((size.width * scale).rounded()), Int((size.height * scale).rounded()))
    let middle = CGPoint(x: size.width / 2, y: size.height / 2)
    let fit = hasInkAtTheEdge(page, leaning: lean) ? room(for: size, leaning: lean) : 1
    let move = CGAffineTransform(translationX: middle.x, y: middle.y).scaledBy(x: fit, y: fit)
      .rotated(by: -lean).translatedBy(x: -middle.x, y: -middle.y)
    let edge = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.04, dy: size.height * 0.04)
    let paper = page.paperColour(around: edge)
    guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw NotStraightened.notDrawn }
    context.setFillColor(
      CGColor(
        srgbRed: CGFloat(paper.red) / 255, green: CGFloat(paper.green) / 255, blue: CGFloat(paper.blue) / 255, alpha: 1)
    )
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.scaleBy(x: scale, y: scale)
    context.concatenate(move)
    context.interpolationQuality = .high
    guard page.drawSheet(in: context), let picture = context.makeImage() else {
      throw NotStraightened.notDrawn
    }
    return StraightPage(
      picture: try PagePicture(withoutColour(picture) ?? picture), size: size, move: { $0.applying(move) })
  }

  /// How much smaller a page has to be so that all of it stays on the paper when it is turned.
  private static func room(for size: CGSize, leaning lean: Double) -> CGFloat {
    let (sine, cosine) = (abs(sin(lean)), cos(lean))
    return min(
      size.width / (size.width * cosine + size.height * sine), size.height / (size.height * cosine + size.width * sine))
  }

  /// Whether something would be cut off at the corners.
  private static func hasInkAtTheEdge(_ page: Page, leaning lean: Double) -> Bool {
    guard let ink = Ink(page) else { return true }
    return ink.count(leaving: lean) > 12
  }

  /// The same picture in shades of grey if that is all there is in it. It takes a third of the room.
  private static func withoutColour(_ picture: CGImage) -> CGImage? {
    let (width, height) = (picture.width, picture.height)
    guard let data = picture.dataProvider?.data, let bytes = CFDataGetBytePtr(data),
      CFDataGetLength(data) >= picture.bytesPerRow * height
    else { return nil }
    for row in stride(from: 0, to: height, by: 3) {
      var place = row * picture.bytesPerRow
      for _ in stride(from: 0, to: width, by: 3) {
        let (red, green, blue) = (Int(bytes[place]), Int(bytes[place + 1]), Int(bytes[place + 2]))
        if max(red, green, blue) - min(red, green, blue) > 10 { return nil }
        place += 12
      }
    }
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGImageAlphaInfo.none.rawValue)
    context?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context?.makeImage()
  }
}

/// The dark points of a page, from its middle.
private struct Ink {
  private static let width = 900
  private var points: [(x: Float, y: Float, weight: Float)] = []
  private let size: (width: Int, height: Int)

  init?(_ page: Page) {
    self.init(aspect: page.size.height / page.size.width) { context, area in
      context.scaleBy(x: area.width / page.size.width, y: area.height / page.size.height)
      return page.drawSheet(in: context)
    }
  }

  init?(_ picture: CGImage) {
    self.init(aspect: CGFloat(picture.height) / CGFloat(picture.width)) { context, area in
      context.interpolationQuality = .medium
      context.draw(picture, in: area)
      return true
    }
  }

  private init?(aspect: CGFloat, _ draw: (CGContext, CGRect) -> Bool) {
    let height = Int(CGFloat(Self.width) * aspect)
    guard (20...9_000).contains(height) else { return nil }
    size = (Self.width, height)
    var pixels = [UInt8](repeating: 255, count: Self.width * height)
    let isDrawn = pixels.withUnsafeMutableBytes { memory -> Bool in
      guard
        let context = CGContext(
          data: memory.baseAddress, width: Self.width, height: height, bitsPerComponent: 8, bytesPerRow: Self.width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      let area = CGRect(x: 0, y: 0, width: Self.width, height: height)
      context.setFillColor(gray: 1, alpha: 1)
      context.fill(area)
      return draw(context, area)
    }
    guard isDrawn else { return nil }
    // Darker than the paper by a good deal, however grey that is.
    var counts = [Int](repeating: 0, count: 256)
    for pixel in pixels { counts[Int(pixel)] += 1 }
    var left = pixels.count / 2
    let paper = counts.firstIndex { count in
      left -= count
      return left <= 0
    }
    let limit = max((paper ?? 255) - 70, 40)
    for row in 2..<height - 2 {
      for column in 2..<Self.width - 2 where pixels[row * Self.width + column] < limit {
        points.append(
          (
            Float(column - Self.width / 2), Float(height / 2 - row),
            Float(255 - Int(pixels[row * Self.width + column]))
          ))
      }
    }
    // A page that is mostly dark is a photo of something.
    guard points.count > 50, points.count < pixels.count / 3 else { return nil }
  }

  func sharpness(at angle: Double) -> Double {
    let (sine, cosine) = (Float(sin(angle)), Float(cos(angle)))
    var rows = [Float](repeating: 0, count: size.height + 2 * size.width)
    let middle = Float(size.height / 2 + size.width)
    for point in points {
      let place = point.y * cosine - point.x * sine + middle
      let row = Int(place)
      let part = place - Float(row)
      rows[row] += point.weight * (1 - part)
      rows[row + 1] += point.weight * part
    }
    // Two rows at a time, because ink falls into one row at some angles and between two at others.
    var sum = 0.0
    for row in 3..<rows.count {
      let change = Double(rows[row] + rows[row - 1] - rows[row - 2] - rows[row - 3])
      sum += change * change
    }
    return sum
  }

  /// How many points leave the page when it is turned straight.
  func count(leaving lean: Double) -> Int {
    let (sine, cosine) = (Float(sin(-lean)), Float(cos(lean)))
    let (right, top) = (Float(size.width / 2), Float(size.height / 2))
    return points.count { point in
      abs(point.x * cosine - point.y * sine) > right || abs(point.x * sine + point.y * cosine) > top
    }
  }
}
