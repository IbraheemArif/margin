import CoreGraphics
import Foundation

/// What colour the paper has in some place.
public struct PaperColour: Equatable, Hashable, Sendable, Codable {
  public var red: UInt8
  public var green: UInt8
  public var blue: UInt8

  public static let white = PaperColour(red: 255, green: 255, blue: 255)

  public init(red: UInt8, green: UInt8, blue: UInt8) {
    self.red = red
    self.green = green
    self.blue = blue
  }

  public var cgColour: CGColor { colour }

  public var colour: CGColor {
    CGColor(
      srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
  }
}

extension Page {
  /// The colour there is most of close around an area, as the page looks now.
  public func paperColour(around area: CGRect) -> PaperColour {
    let room: CGFloat = 5
    let whole = area.insetBy(dx: -room, dy: -room).intersection(CGRect(origin: .zero, size: size))
    guard !whole.isNull, whole.width > 0, whole.height > 0 else { return .white }
    let scale = min(2, 900 / max(whole.width, whole.height))
    let (width, height) = (Int((whole.width * scale).rounded(.up)), Int((whole.height * scale).rounded(.up)))
    guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return .white }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -whole.minX, y: -whole.minY)
    draw(in: context)
    context.flush()
    guard let memory = context.data?.assumingMemoryBound(to: UInt8.self) else { return .white }

    /// Alike colours are counted together, because a scan has no two pixels that are the same.
    var counts: [Int: (count: Int, red: Int, green: Int, blue: Int)] = [:]
    let inner = area.insetBy(dx: -1, dy: -1)
    for row in 0..<height {
      for column in 0..<width {
        let place = CGPoint(
          x: whole.minX + (CGFloat(column) + 0.5) / scale, y: whole.maxY - (CGFloat(row) + 0.5) / scale)
        guard !inner.contains(place) else { continue }
        let start = row * context.bytesPerRow + column * 4
        let (red, green, blue) = (Int(memory[start]), Int(memory[start + 1]), Int(memory[start + 2]))
        var known = counts[(red / 16) * 256 + (green / 16) * 16 + blue / 16] ?? (0, 0, 0, 0)
        known = (known.count + 1, known.red + red, known.green + green, known.blue + blue)
        counts[(red / 16) * 256 + (green / 16) * 16 + blue / 16] = known
      }
    }
    guard let most = counts.values.max(by: { $0.count < $1.count }) else { return .white }
    func mean(_ sum: Int) -> UInt8 { UInt8(clamping: (sum + most.count / 2) / most.count) }
    return PaperColour(red: mean(most.red), green: mean(most.green), blue: mean(most.blue))
  }
}

extension Page {
  /// Round everything that is printed or drawn on it, or nil if it is empty.
  public var printedArea: CGRect? {
    let scale = min(1, 1_200 / max(size.width, size.height))
    let (width, height) = (Int(size.width * scale), Int(size.height * scale))
    guard width > 8, height > 8 else { return nil }
    var pixels = [UInt8](repeating: 255, count: width * height)
    let isDrawn = pixels.withUnsafeMutableBytes { memory -> Bool in
      guard
        let context = CGContext(
          data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.setFillColor(gray: 1, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      context.scaleBy(x: scale, y: scale)
      return draw(in: context)
    }
    guard isDrawn else { return nil }
    var counts = [Int](repeating: 0, count: 256)
    for pixel in pixels { counts[Int(pixel)] += 1 }
    let paper = counts.indices.max { counts[$0] < counts[$1] } ?? 255
    var (left, right, top, bottom) = (width, -1, height, -1)
    // At the very edge there can be a trace of what is behind the page.
    for row in 2..<height - 2 {
      for column in 2..<width - 2 where abs(Int(pixels[row * width + column]) - paper) > 28 {
        (left, right) = (min(left, column), max(right, column))
        (top, bottom) = (min(top, row), max(bottom, row))
      }
    }
    guard right >= left, bottom >= top else { return nil }
    return CGRect(
      x: CGFloat(left) / scale, y: CGFloat(height - 1 - bottom) / scale, width: CGFloat(right - left + 1) / scale,
      height: CGFloat(bottom - top + 1) / scale)
  }
}
