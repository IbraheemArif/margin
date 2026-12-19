import Foundation
import MarginUI

/// Carries a point from one place to another along a spring without a bounce. It can be stopped or
/// sent elsewhere at any moment, and goes on from where it is and as fast as it was.
@MainActor
final class ScrollGlider {
  private var timer: Timer?
  private var start = ContinuousClock.now
  private var from = CGPoint.zero
  private var to = CGPoint.zero
  private var pace = CGVector.zero
  private var stiffness: CGFloat = 1
  private var move: (CGPoint) -> Void = { _ in }

  var isMoving: Bool { timer != nil }

  func go(
    from: CGPoint, to: CGPoint, seconds: Double, move: @escaping (CGPoint) -> Void
  ) {
    let pace = isMoving ? self.pace(after: elapsed) : .zero
    (self.from, self.to, self.pace, self.move) = (from, to, pace, move)
    stiffness = 2 * .pi / seconds
    start = .now
    guard timer == nil else { return }
    let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.step() }
    }
    // Also while the mouse button is down, when ordinary timers wait.
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    timer?.invalidate()
    timer = nil
  }

  /// Goes to the end at once.
  func finish() {
    guard isMoving else { return }
    stop()
    move(to)
  }

  private var elapsed: CGFloat { CGFloat((ContinuousClock.now - start) / .seconds(1)) }

  private func step() {
    let time = elapsed
    let left = CGVector(
      dx: distance(from.x - to.x, pace.dx, time), dy: distance(from.y - to.y, pace.dy, time))
    if abs(left.dx) < 0.3, abs(left.dy) < 0.3, time > 0.05 {
      stop()
      move(to)
    } else {
      move(CGPoint(x: to.x + left.dx, y: to.y + left.dy))
    }
  }

  /// How far it still is from its end. This is a spring with just enough damping not to bounce.
  private func distance(_ start: CGFloat, _ pace: CGFloat, _ time: CGFloat) -> CGFloat {
    (start + (pace + stiffness * start) * time) * exp(-stiffness * time)
  }

  private func pace(after time: CGFloat) -> CGVector {
    func pace(_ start: CGFloat, _ first: CGFloat) -> CGFloat {
      let push = first + stiffness * start
      return (push - stiffness * (start + push * time)) * exp(-stiffness * time)
    }
    return CGVector(dx: pace(from.x - to.x, self.pace.dx), dy: pace(from.y - to.y, self.pace.dy))
  }
}
