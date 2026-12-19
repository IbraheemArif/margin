import AppKit
import MarginUI
import QuartzCore

/// Moves layers the way the design says, from wherever they are on the screen just now.
///
/// That is what makes every movement something that can be turned round halfway: a new one always
/// starts where the old one is, and not where it would have ended.
@MainActor
enum Glide {
  static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  /// Puts a layer in its new place, and lets it be seen on its way there.
  ///
  /// - Parameter shift: How far what it lies on was scrolled at the same time. It still begins where it
  ///   was seen.
  static func move(
    _ layer: CALayer, to position: CGPoint, scrolledBy shift: CGSize = .zero, seconds: Double
  ) {
    var start = layer.presentation()?.position ?? layer.position
    start.x += shift.width
    start.y += shift.height
    layer.position = position
    guard abs(start.x - position.x) > 0.01 || abs(start.y - position.y) > 0.01, !reducesMotion else {
      return layer.removeAnimation(forKey: "glide")
    }
    let spring = spring("position", seconds)
    spring.fromValue = start
    spring.toValue = position
    layer.add(spring, forKey: "glide")
  }

  /// The same for a size, such as a page that was turned on its side.
  static func resize(_ layer: CALayer, to bounds: CGRect, seconds: Double) {
    let start = layer.presentation()?.bounds ?? layer.bounds
    layer.bounds = bounds
    guard start != bounds, !reducesMotion else { return }
    let spring = spring("bounds", seconds)
    spring.fromValue = start
    spring.toValue = bounds
    layer.add(spring, forKey: "resize")
  }

  static func turn(_ layer: CALayer, from angle: CGFloat, seconds: Double) {
    guard !reducesMotion else { return fadeIn(layer) }
    let spring = spring("transform.rotation.z", seconds)
    spring.fromValue = angle
    spring.toValue = 0
    layer.add(spring, forKey: "turn")
  }

  static func fadeIn(_ layer: CALayer, seconds: Double = Motion.hover.seconds) {
    fade(layer, from: 0, to: 1, seconds: seconds)
  }

  /// Fades a layer out and takes it away.
  static func fadeOut(_ layer: CALayer, seconds: Double = Motion.hover.seconds) {
    let opacity = layer.presentation()?.opacity ?? layer.opacity
    layer.opacity = 0
    CATransaction.begin()
    CATransaction.setCompletionBlock { MainActor.assumeIsolated { layer.removeFromSuperlayer() } }
    fade(layer, from: opacity, to: 0, seconds: seconds)
    CATransaction.commit()
  }

  private static func fade(_ layer: CALayer, from: Float, to: Float, seconds: Double) {
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = from
    fade.toValue = to
    fade.duration = reducesMotion ? Motion.fade : seconds
    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(fade, forKey: "fade")
  }

  private static func spring(_ key: String, _ seconds: Double) -> CASpringAnimation {
    let spring = CASpringAnimation(perceptualDuration: seconds, bounce: 0)
    spring.keyPath = key
    spring.duration = spring.settlingDuration
    return spring
  }

  /// Changes layers at once. They would fade by themselves otherwise.
  static func still(_ work: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    work()
    CATransaction.commit()
  }
}

/// A layer that changes only when it is told to.
class StillLayer: CALayer {
  override init() { super.init() }
  override init(layer: Any) { super.init(layer: layer) }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Layers are never read from a file.") }

  nonisolated override func action(forKey event: String) -> (any CAAction)? { nil }
}
