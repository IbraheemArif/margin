import AppKit
import MarginUI
import QuartzCore

/// Moves layers the way the design says, from wherever they are on the screen just now.
///
/// That is what makes every movement something that can be turned round halfway: a new one always
/// starts where the old one is, and not where it would have ended.
@MainActor
enum Glide {
  static var reducesMotion: Bool { ReduceMotion.isOn }

  /// Puts a layer in its new place, and lets it be seen on its way there.
  ///
  /// What is left of the way is added to wherever the layer is. So it still ends there if that is another place by then,
  /// as it is when fingers change the size of the pages meanwhile.
  ///
  /// - Parameter shift: How far what it lies on was scrolled at the same time. It still begins where it
  ///   was seen.
  static func move(
    _ layer: CALayer, to position: CGPoint, scrolledBy shift: CGSize = .zero, seconds: Double
  ) {
    var start = seen(layer).position
    start.x += shift.width
    start.y += shift.height
    layer.position = position
    guard abs(start.x - position.x) > 0.01 || abs(start.y - position.y) > 0.01, !reducesMotion else {
      return layer.removeAnimation(forKey: "glide")
    }
    let spring = spring("position", seconds)
    spring.isAdditive = true
    spring.fromValue = CGPoint(x: start.x - position.x, y: start.y - position.y)
    spring.toValue = CGPoint.zero
    layer.add(spring, forKey: "glide")
  }

  /// Lets something that has its new place already come from where it was, whatever else moves it. Several of them add
  /// up, so that it can be turned round halfway.
  static func slide(_ layer: CALayer, from distance: CGFloat, seconds: Double) {
    guard abs(distance) > 0.5, !reducesMotion else { return }
    let spring = spring("position.x", seconds)
    spring.isAdditive = true
    spring.fromValue = distance
    spring.toValue = 0
    layer.add(spring, forKey: "slide " + UUID().uuidString)
  }

  /// The same for a size, such as a page that was turned on its side.
  static func resize(_ layer: CALayer, to bounds: CGRect, seconds: Double) {
    let start = seen(layer).bounds
    layer.bounds = bounds
    guard start != bounds, !reducesMotion else { return }
    let spring = spring("bounds", seconds)
    spring.isAdditive = true
    spring.fromValue = CGRect(
      x: start.minX - bounds.minX, y: start.minY - bounds.minY, width: start.width - bounds.width,
      height: start.height - bounds.height)
    spring.toValue = CGRect.zero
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

  /// Fades a view from how it is seen just now, so that it can be turned round halfway. Then `done` is only called at
  /// the end of the last one.
  static func fade(
    _ layer: CALayer, of view: NSView, from start: Float? = nil, to end: Float, seconds: Double,
    then done: @escaping @MainActor () -> Void
  ) {
    let start = start ?? layer.presentation()?.opacity ?? layer.opacity
    view.alphaValue = CGFloat(end)
    let turn = UUID().uuidString
    layer.setValue(turn, forKey: "fading")
    CATransaction.begin()
    CATransaction.setCompletionBlock {
      MainActor.assumeIsolated { if layer.value(forKey: "fading") as? String == turn { done() } }
    }
    fade(layer, from: start, to: end, seconds: seconds)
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

  /// A layer as it is on the screen. One that doesn't move is where it was put last. Its presentation says that only once
  /// it was handed over, and what a hand led the pages to may have been laid out just now.
  private static func seen(_ layer: CALayer) -> CALayer {
    layer.animationKeys()?.isEmpty ?? true ? layer : layer.presentation() ?? layer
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

/// Layers that belong together and are drawn one by one onto what lies under all of them, where a plain layer is drawn as
/// one picture. It has no look of its own: no opacity, no mask and no edges that cut.
final class StillGroup: CATransformLayer {
  override init() { super.init() }
  override init(layer: Any) { super.init(layer: layer) }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Layers are never read from a file.") }

  nonisolated override func action(forKey event: String) -> (any CAAction)? { nil }
}
