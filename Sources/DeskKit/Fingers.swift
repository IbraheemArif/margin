import AppKit
import MarginApp
import Metal
import QuartzCore

// Two fingers on a trackpad, report by report, for whoever measures each of them.

extension Hand {
  /// One report of two fingers moving apart or together, as the trackpad sends them. Places are measured from the top
  /// left of the window.
  public func magnify(_ phase: NSEvent.Phase, by amount: CGFloat = 0, at place: CGPoint) {
    let point = CGPoint(x: place.x, y: window.frame.height - place.y)
    let event = FingerEvent(.magnify, at: point, window, phase: phase, amount: amount)
    (window.contentView?.superview?.hitTest(point) ?? desk.scrollView).magnify(with: event)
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
  private let number: Int

  @MainActor
  init(_ kind: NSEvent.EventType, at place: CGPoint, _ window: NSWindow, phase: NSEvent.Phase, amount: CGFloat) {
    (self.kind, self.place, target, part, self.amount) = (kind, place, window, phase, amount)
    number = window.windowNumber
    super.init()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Events are never read from a file.") }

  override var type: NSEvent.EventType { kind }
  override var locationInWindow: NSPoint { place }
  override var window: NSWindow? { target }
  override var windowNumber: Int { number }
  override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
  override var modifierFlags: NSEvent.ModifierFlags { [] }
  override var phase: NSEvent.Phase { part }
  override var magnification: CGFloat { amount }
}

/// Draws a window the way the Mac's window server does, with the same compositor, and says how long a picture takes.
///
/// The window is worked unseen, so the window server has nothing to do for it. This does that work here instead, at
/// the size the window would have on a screen: every layer, shadow, mask and filter, for each picture anew.
@MainActor
public final class Compositor {
  private let renderer: CARenderer
  private let queue: any MTLCommandQueue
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
    (self.queue, self.layer) = (queue, layer)
    renderer = CARenderer(
      mtlTexture: texture, options: [kCARendererColorSpace: colours, kCARendererMetalCommandQueue: queue])
    home = (layer.superlayer, layer.superlayer?.sublayers?.firstIndex(of: layer), layer.position, layer.anchorPoint)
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
  }

  /// Draws one picture of all of it, and returns how many milliseconds that took, until the graphics card was done.
  public func draw() -> Double {
    let start = ContinuousClock.now
    renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
    renderer.addUpdate(renderer.bounds)
    renderer.render()
    renderer.endFrame()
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
