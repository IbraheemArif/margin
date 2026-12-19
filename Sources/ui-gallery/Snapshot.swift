import AppKit
import Metal
import QuartzCore
import SwiftUI

enum SnapshotError: Error {
  case noGraphics
  case noPicture(String)
}

/// Draws views the way the screen does, with the same layers and the same compositor, in a window that is never shown.
@MainActor
final class Snapshot {
  private let device: any MTLDevice
  private let colors: CGColorSpace

  init() throws {
    guard let device = MTLCreateSystemDefaultDevice(), let colors = CGColorSpace(name: CGColorSpace.sRGB) else {
      throw SnapshotError.noGraphics
    }
    self.device = device
    self.colors = colors
  }

  func image<Content: View>(
    of view: Content, size: CGSize, scale: CGFloat = 2, appearance: NSAppearance.Name = .darkAqua
  ) throws -> CGImage {
    let host = NSHostingView(
      rootView: view.environment(\.displayScale, scale).frame(width: size.width, height: size.height))
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: appearance)
    window.backgroundColor = .clear
    window.isOpaque = false
    window.contentView = host
    // Views that measure themselves need a few turns to settle.
    for _ in 0..<6 {
      host.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    defer { window.close() }

    let width = Int(size.width * scale)
    let height = Int(size.height * scale)
    let description = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    description.usage = [.renderTarget, .shaderRead]
    description.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: description), let queue = device.makeCommandQueue(),
      let content = host.layer
    else { throw SnapshotError.noGraphics }

    let renderer = CARenderer(
      mtlTexture: texture, options: [kCARendererColorSpace: colors, kCARendererMetalCommandQueue: queue])
    // A layer of our own holds the content, because AppKit keeps resetting the transform of the window's.
    let root = CALayer()
    root.anchorPoint = .zero
    root.frame = CGRect(x: 0, y: 0, width: width, height: height)
    root.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
    prepare(content, scale: scale)
    root.addSublayer(content)
    content.anchorPoint = .zero
    content.position = .zero
    renderer.layer = root
    renderer.bounds = CGRect(x: 0, y: 0, width: width, height: height)
    // The compositor only sees what has been committed, and that includes the line above.
    CATransaction.flush()
    renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
    renderer.addUpdate(renderer.bounds)
    renderer.render()
    renderer.endFrame()
    let fence = queue.makeCommandBuffer()
    fence?.commit()
    fence?.waitUntilCompleted()

    let rowBytes = width * 4
    var pixels = [UInt8](repeating: 0, count: rowBytes * height)
    texture.getBytes(
      &pixels, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    // The compositor draws from the bottom up.
    var upright = Data(capacity: pixels.count)
    for row in (0..<height).reversed() { upright.append(contentsOf: pixels[(row * rowBytes)..<((row + 1) * rowBytes)]) }
    let layout = CGBitmapInfo(
      rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    guard let provider = CGDataProvider(data: upright as CFData),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes, space: colors,
        bitmapInfo: layout, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { throw SnapshotError.noGraphics }
    return image
  }

  /// Gets the layers ready for a compositor that isn't the screen's.
  private func prepare(_ layer: CALayer, scale: CGFloat) {
    // The Mac this runs on may have a screen with another scale, and the layers were made for that one.
    if layer.contentsScale != scale {
      layer.contentsScale = scale
      layer.setNeedsDisplay()
      layer.displayIfNeeded()
    }
    layer.sublayers?.forEach { prepare($0, scale: scale) }
  }

  /// Makes a picture smaller in steps of a half, so that thin lines fade and don't break up.
  static func reduced(_ image: CGImage, width: Int) throws -> CGImage {
    var image = image
    while image.width > width {
      let next = max(width, image.width / 2)
      let height = Int((Double(image.height) * Double(next) / Double(image.width)).rounded())
      guard
        let context = CGContext(
          data: nil, width: next, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { throw SnapshotError.noGraphics }
      context.interpolationQuality = .high
      context.draw(image, in: CGRect(x: 0, y: 0, width: next, height: height))
      guard let smaller = context.makeImage() else { throw SnapshotError.noGraphics }
      image = smaller
    }
    return image
  }

  /// A picture for a view. SwiftUI leaves a plain `CGImage` for the screen to unpack later, which never happens here,
  /// but it unpacks an `NSImage` at once.
  static func picture(_ image: CGImage) -> Image {
    Image(nsImage: NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height)))
  }

  func write(_ image: CGImage, to url: URL) throws {
    let picture = NSBitmapImageRep(cgImage: image)
    guard let data = picture.representation(using: .png, properties: [:]) else {
      throw SnapshotError.noPicture(url.lastPathComponent)
    }
    try data.write(to: url)
  }
}
