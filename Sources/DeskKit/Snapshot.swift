import AppKit
import MarginUI
import Metal
import QuartzCore

public enum SnapshotError: Error {
  case noGraphics
}

/// Takes a picture of a window of this process with the compositor that also draws the screen, so
/// nobody has to allow a screen recording and the window doesn't have to be seen.
@MainActor
public final class Snapshot {
  private let device: any MTLDevice
  private let colours: CGColorSpace

  public init() throws {
    guard let device = MTLCreateSystemDefaultDevice(),
      let colours = CGColorSpace(name: CGColorSpace.sRGB)
    else { throw SnapshotError.noGraphics }
    (self.device, self.colours) = (device, colours)
  }

  /// Everything in the window. It goes on as before afterwards.
  ///
  /// What macOS draws itself can't be had this way: the window's three buttons and its round
  /// corners. `framed` puts drawn ones in their place.
  public func picture(of window: NSWindow, scale: CGFloat = 2) throws -> CGImage {
    guard let frame = window.contentView, let layer = frame.layer else {
      throw SnapshotError.noGraphics
    }
    frame.layoutSubtreeIfNeeded()
    frame.displayIfNeeded()
    CATransaction.flush()
    let size = frame.bounds.size
    let (width, height) = (Int(size.width * scale), Int(size.height * scale))
    let description = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    description.usage = [.renderTarget, .shaderRead]
    description.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: description),
      let queue = device.makeCommandQueue()
    else { throw SnapshotError.noGraphics }

    let renderer = CARenderer(
      mtlTexture: texture,
      options: [kCARendererColorSpace: colours, kCARendererMetalCommandQueue: queue])
    // The window's layer is borrowed for a moment, and given back to where it was.
    let home = layer.superlayer
    let index = home?.sublayers?.firstIndex(of: layer)
    let (place, anchor) = (layer.position, layer.anchorPoint)
    let root = CALayer()
    root.anchorPoint = .zero
    root.frame = CGRect(x: 0, y: 0, width: width, height: height)
    root.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    root.addSublayer(layer)
    layer.anchorPoint = .zero
    layer.position = .zero
    renderer.layer = root
    renderer.bounds = root.frame
    CATransaction.commit()
    CATransaction.flush()
    renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
    renderer.addUpdate(renderer.bounds)
    renderer.render()
    renderer.endFrame()
    let fence = queue.makeCommandBuffer()
    fence?.commit()
    fence?.waitUntilCompleted()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.removeFromSuperlayer()
    layer.anchorPoint = anchor
    layer.position = place
    if let home, let index { home.insertSublayer(layer, at: UInt32(index)) }
    CATransaction.commit()
    CATransaction.flush()
    return try picture(from: texture, width, height)
  }

  private func picture(from texture: any MTLTexture, _ width: Int, _ height: Int) throws -> CGImage {
    let rowBytes = width * 4
    var pixels = [UInt8](repeating: 0, count: rowBytes * height)
    texture.getBytes(
      &pixels, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    // The compositor draws from the bottom up.
    var upright = Data(capacity: pixels.count)
    for row in (0..<height).reversed() {
      upright.append(contentsOf: pixels[(row * rowBytes)..<((row + 1) * rowBytes)])
    }
    let layout = CGBitmapInfo(
      rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
        | CGBitmapInfo.byteOrder32Little.rawValue)
    guard let provider = CGDataProvider(data: upright as CFData),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: rowBytes, space: colours, bitmapInfo: layout, provider: provider, decode: nil,
        shouldInterpolate: true, intent: .defaultIntent)
    else { throw SnapshotError.noGraphics }
    return image
  }

  /// Adds the three buttons where the window has its real ones, and its round corners.
  ///
  /// - Parameter corner: How round they are, in points. With 0 all of the picture is there, for whoever cuts it.
  public static func framed(_ image: CGImage, _ window: NSWindow, scale: CGFloat = 2, corner: CGFloat = 12) -> CGImage {
    guard
      let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return image }
    let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let corner = corner * scale
    context.addPath(
      CGPath(roundedRect: whole, cornerWidth: corner, cornerHeight: corner, transform: nil))
    context.clip()
    context.draw(image, in: whole)
    let buttons: [(NSWindow.ButtonType, UInt32)] = [
      (.closeButton, 0xFF5F57), (.miniaturizeButton, 0xFEBC2E), (.zoomButton, 0x28C840),
    ]
    for (kind, colour) in buttons {
      guard let button = window.standardWindowButton(kind) else { continue }
      let place = button.convert(button.bounds, to: nil)
      context.setFillColor(Tint(colour).cgColor)
      context.fillEllipse(
        in: CGRect(
          x: (place.midX - 6) * scale, y: (place.midY - 6) * scale, width: 12 * scale,
          height: 12 * scale))
    }
    return context.makeImage() ?? image
  }

  public static func write(_ image: CGImage, to url: URL) throws {
    guard
      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw SnapshotError.noGraphics }
    try data.write(to: url)
  }
}

extension CGImage {
  /// A part of it as plain numbers, for comparing. The area is counted from the top left.
  public func pixels(in area: CGRect) -> [UInt8] {
    guard let data = dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return [] }
    let area = area.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
    return (Int(area.minY)..<Int(area.maxY)).flatMap { row in
      Array(
        UnsafeBufferPointer(
          start: bytes + row * bytesPerRow + Int(area.minX) * 4, count: Int(area.width) * 4))
    }
  }

  /// The colour of one pixel, counted from the top left, as red, green and blue from 0 to 255.
  public func colour(x: Int, y: Int) -> (red: Int, green: Int, blue: Int)? {
    guard (0..<width).contains(x), (0..<height).contains(y), let data = dataProvider?.data,
      let bytes = CFDataGetBytePtr(data)
    else { return nil }
    let pixel = bytes + y * bytesPerRow + x * 4
    return (Int(pixel[2]), Int(pixel[1]), Int(pixel[0]))
  }
}
