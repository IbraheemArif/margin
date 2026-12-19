import AppKit
import MarginUI
import QuartzCore

/// Carries a point from one place to another along a spring without a bounce. It can be stopped or
/// sent elsewhere at any moment, and goes on from where it is and as fast as it was.
@MainActor
final class ScrollGlider {
  /// What the point stands for, because not everything may be broken off halfway.
  enum Purpose {
    /// Going to a place someone chose.
    case place
    /// The wheel of a mouse, or a key. Both go in steps, and each begins where the last one ends.
    case step
    /// Not a place at all, but how large the pages are.
    case size
  }

  private(set) var purpose = Purpose.place
  /// The end of the way.
  var goal: CGPoint { to }
  private var timer: Timer?
  private var link: CADisplayLink?
  private var steppedAt = ContinuousClock.now
  private var start = ContinuousClock.now
  private var from = CGPoint.zero
  private var to = CGPoint.zero
  private var pace = CGVector.zero
  private var stiffness: CGFloat = 1
  private var move: (CGPoint) -> Void = { _ in }

  var isMoving: Bool { timer != nil }

  func go(
    _ purpose: Purpose, from: CGPoint, to: CGPoint, seconds: Double, on screen: NSScreen?,
    move: @escaping (CGPoint) -> Void
  ) {
    // How fast the size changes says nothing about how fast to scroll.
    let goesOn = isMoving && (purpose == .size) == (self.purpose == .size)
    let pace = goesOn ? self.pace(after: elapsed) : .zero
    self.purpose = purpose
    (self.from, self.to, self.pace, self.move) = (from, to, pace, move)
    stiffness = 2 * .pi / seconds
    start = .now
    guard timer == nil else { return }
    steppedAt = start
    // In step with the screen, so that every picture of it is one step further.
    let link = screen?.displayLink(
      target: Beat { [weak self] in self?.step() }, selector: #selector(Beat.fire))
    link?.add(to: .main, forMode: .common)
    self.link = link
    // A screen that is off or asleep has no beat, and the way has to end all the same.
    let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.link == nil || ContinuousClock.now - self.steppedAt > .milliseconds(50)
        else { return }
        self.step()
      }
    }
    // Also while the mouse button is down, when ordinary timers wait.
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    link?.invalidate()
    link = nil
  }

  /// Goes to the end at once.
  func finish() {
    guard isMoving else { return }
    stop()
    move(to)
  }

  private var elapsed: CGFloat { CGFloat((ContinuousClock.now - start) / .seconds(1)) }

  private func step() {
    guard isMoving else { return }
    steppedAt = .now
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

/// Is told by the screen each time it is about to show another picture.
private final class Beat: NSObject {
  private let work: @MainActor () -> Void

  init(_ work: @escaping @MainActor () -> Void) { self.work = work }

  @MainActor @objc func fire() { work() }
}
