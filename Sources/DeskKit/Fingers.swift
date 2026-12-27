import AppKit
import MarginApp
import Metal
import QuartzCore

// Two fingers on a trackpad, report by report, for whoever measures each of them.

extension Hand {
  /// One report of two fingers moving apart or together, as the trackpad sends them. Places are measured from the top
  /// left of the window.
  ///
  /// - Parameter time: When the trackpad made the report, counted from when the Mac was started. It reaches the app a
  ///   little later, and not always equally late. Nil is now.
  public func magnify(
    _ phase: NSEvent.Phase, by amount: CGFloat = 0, at place: CGPoint, time: TimeInterval? = nil
  ) {
    let point = CGPoint(x: place.x, y: window.frame.height - place.y)
    let event = FingerEvent(.magnify, at: point, window, phase: phase, amount: amount, time: time)
    (window.contentView?.superview?.hitTest(point) ?? desk.scrollView).magnify(with: event)
  }

  /// One report of two fingers moving over the trackpad, with everything that a real one says of itself: that they
  /// touched down, move or were lifted. Positive goes down the page.
  public func slide(
    _ phase: NSEvent.Phase, by distance: CGFloat = 0, flags: NSEvent.ModifierFlags = [], at place: CGPoint,
    time: TimeInterval? = nil
  ) {
    let point = CGPoint(x: place.x, y: window.frame.height - place.y)
    let event = FingerEvent(.scrollWheel, at: point, window, phase: phase, amount: -distance, flags: flags, time: time)
    (window.contentView?.superview?.hitTest(point) ?? desk.scrollView).scrollWheel(with: event)
  }

  /// A double tap with two fingers.
  public func doubleTap(at place: CGPoint) {
    let point = CGPoint(x: place.x, y: window.frame.height - place.y)
    let event = FingerEvent(.smartMagnify, at: point, window, phase: [], amount: 0)
    (window.contentView?.superview?.hitTest(point) ?? desk.scrollView).smartMagnify(with: event)
  }
}

/// Two fingers on a trackpad. macOS has no public way to make such a report.
private final class FingerEvent: NSEvent {
  private let kind: NSEvent.EventType
  private let place: CGPoint
  private let target: NSWindow
  private let part: NSEvent.Phase
  private let amount: CGFloat
  private let flags: NSEvent.ModifierFlags
  private let time: TimeInterval
  private let number: Int

  @MainActor
  init(
    _ kind: NSEvent.EventType, at place: CGPoint, _ window: NSWindow, phase: NSEvent.Phase, amount: CGFloat,
    flags: NSEvent.ModifierFlags = [], time: TimeInterval? = nil
  ) {
    (self.kind, self.place, target, part, self.amount, self.flags) = (kind, place, window, phase, amount, flags)
    self.time = time ?? ProcessInfo.processInfo.systemUptime
    number = window.windowNumber
    super.init()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Events are never read from a file.") }

  override var type: NSEvent.EventType { kind }
  override var locationInWindow: NSPoint { place }
  override var window: NSWindow? { target }
  override var windowNumber: Int { number }
  override var timestamp: TimeInterval { time }
  override var modifierFlags: NSEvent.ModifierFlags { flags }
  override var phase: NSEvent.Phase { part }
  override var magnification: CGFloat { amount }
  override var momentumPhase: NSEvent.Phase { [] }
  override var hasPreciseScrollingDeltas: Bool { true }
  override var scrollingDeltaX: CGFloat { 0 }
  override var scrollingDeltaY: CGFloat { amount }
  override var deltaX: CGFloat { 0 }
  override var deltaY: CGFloat { amount }

  /// What a scroll view of the Mac looks at as well, when the fingers scroll it.
  override var cgEvent: CGEvent? {
    guard kind == .scrollWheel else { return nil }
    let event = CGEvent(
      scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(amount.rounded()), wheel2: 0, wheel3: 0)
    event?.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    let phases: [(NSEvent.Phase, Int64)] = [
      (.began, 1), (.changed, 2), (.ended, 4), (.cancelled, 8), (.mayBegin, 128),
    ]
    event?.setIntegerValueField(.scrollWheelEventScrollPhase, value: phases.first { $0.0 == part }?.1 ?? 0)
    return event
  }
}

/// Draws a window the way the Mac's window server does, with the same compositor, and says how long a picture takes.
///
/// The window is worked unseen, so the window server has nothing to do for it. This does that work here instead, at
/// the size the window would have on a screen: every layer, shadow, mask and filter, for each picture anew.
@MainActor
public final class Compositor {
  private let renderer: CARenderer
  private let queue: any MTLCommandQueue
  private let texture: any MTLTexture
  private let sights = SightPool()
  /// Pictures that haven't been handed out yet.
  private let onTheWay = DispatchGroup()
  private let root = CALayer()
  private let layer: CALayer
  private let home: (layer: CALayer?, index: Int?, place: CGPoint, anchor: CGPoint)

  /// Takes the window's layers until `giveBack`.
  ///
  /// - Parameter scale: How many pixels of the screen make a point.
  public init(_ window: NSWindow, scale: CGFloat) throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
      let colours = CGColorSpace(name: CGColorSpace.sRGB), let frame = window.contentView, let layer = frame.layer
    else { throw SnapshotError.noGraphics }
    let (width, height) = (Int(frame.bounds.width * scale), Int(frame.bounds.height * scale))
    let description = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    description.usage = [.renderTarget, .shaderRead]
    description.storageMode = .private
    guard let texture = device.makeTexture(descriptor: description) else { throw SnapshotError.noGraphics }
    (self.queue, self.texture, self.layer) = (queue, texture, layer)
    renderer = CARenderer(
      mtlTexture: texture, options: [kCARendererColorSpace: colours, kCARendererMetalCommandQueue: queue])
    home = (layer.superlayer, layer.superlayer?.sublayers?.firstIndex(of: layer), layer.position, layer.anchorPoint)
    root.anchorPoint = .zero
    root.frame = CGRect(x: 0, y: 0, width: width, height: height)
    root.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    renderer.layer = root
    renderer.bounds = root.frame
    CATransaction.commit()
    hold()
  }

  /// Puts the window's layers under the compositor. As soon as something in the window is laid out, AppKit takes them back
  /// to where they belong, and the compositor would go on showing the last picture that it had of them.
  private func hold() {
    guard layer.superlayer !== root else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    root.addSublayer(layer)
    layer.anchorPoint = .zero
    layer.position = .zero
    CATransaction.commit()
    CATransaction.flush()
  }

  private func render() {
    renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
    renderer.addUpdate(renderer.bounds)
    renderer.render()
    renderer.endFrame()
  }

  /// Draws one picture and doesn't wait for the graphics card. A part of it is handed out as soon as that is done, on a
  /// thread of its own, and only until `then` returns.
  ///
  /// - Parameter area: In pixels from the top left of the window.
  public func draw(showing area: CGRect, then: @escaping @Sendable (Sight) -> Void) {
    hold()
    render()
    let area = area.integral.intersection(CGRect(x: 0, y: 0, width: texture.width, height: texture.height))
    let (width, height) = (Int(area.width), Int(area.height))
    guard width > 0, height > 0, let copying = queue.makeCommandBuffer(), let pen = copying.makeBlitCommandEncoder(),
      let buffer = sights.take(width * height * 4, queue.device)
    else { return }
    pen.copy(
      from: texture, sourceSlice: 0, sourceLevel: 0,
      // The compositor draws from the bottom up.
      sourceOrigin: MTLOrigin(x: Int(area.minX), y: texture.height - Int(area.maxY), z: 0),
      sourceSize: MTLSize(width: width, height: height, depth: 1), to: buffer, destinationOffset: 0,
      destinationBytesPerRow: width * 4, destinationBytesPerImage: width * height * 4)
    pen.endEncoding()
    onTheWay.enter()
    copying.addCompletedHandler { [sights, onTheWay, sight = Sight(buffer: buffer, width: width, height: height)] _ in
      then(sight)
      sights.giveBack(sight.buffer)
      onTheWay.leave()
    }
    copying.commit()
  }

  /// Waits until everything that was drawn has been handed out.
  public func finish() { onTheWay.wait() }

  /// Draws one picture of all of it, and returns how many milliseconds that took, until the graphics card was done.
  public func draw() -> Double {
    hold()
    let start = ContinuousClock.now
    render()
    let fence = queue.makeCommandBuffer()
    fence?.commit()
    fence?.waitUntilCompleted()
    return (ContinuousClock.now - start) / .milliseconds(1)
  }

  public func giveBack() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.removeFromSuperlayer()
    layer.anchorPoint = home.anchor
    layer.position = home.place
    if let superlayer = home.layer, let index = home.index { superlayer.insertSublayer(layer, at: UInt32(index)) }
    CATransaction.commit()
    CATransaction.flush()
  }
}

/// A part of a picture that the compositor has drawn.
public struct Sight: @unchecked Sendable {
  // The graphics card is done with it, and it is only read by the one who was handed it.
  fileprivate let buffer: any MTLBuffer
  public let width: Int
  public let height: Int

  /// One row of pixels, counted from the top: blue, green, red and strength, a byte for each.
  public func row(_ number: Int) -> UnsafePointer<UInt8> {
    UnsafePointer(
      buffer.contents().assumingMemoryBound(to: UInt8.self) + (height - 1 - number) * width * 4)
  }

  public func picture() -> CGImage? {
    var data = Data(capacity: width * height * 4)
    for number in 0..<height { data.append(row(number), count: width * 4) }
    return CGDataProvider(data: data as CFData).flatMap {
      CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(
          rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
        provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
  }
}

/// Memory for the parts that are handed out, used again and again.
private final class SightPool: @unchecked Sendable {
  private let lock = NSLock()
  private var free: [any MTLBuffer] = []

  func take(_ bytes: Int, _ device: any MTLDevice) -> (any MTLBuffer)? {
    let found = lock.withLock { () -> (any MTLBuffer)? in
      free.firstIndex { $0.length >= bytes && $0.length < bytes * 2 }.map { free.remove(at: $0) }
    }
    return found ?? device.makeBuffer(length: bytes, options: .storageModeShared)
  }

  func giveBack(_ buffer: any MTLBuffer) {
    lock.withLock { if free.count < 8 { free.append(buffer) } }
  }
}
