import AppKit

/// Goes on scrolling while something is held at the edge of the window, however still the hand is.
/// macOS says nothing while the pointer rests, so this asks by itself.
@MainActor
final class EdgePull {
  private var timer: Timer?
  private var depth: () -> CGFloat = { 0 }
  private var pull: () -> Void = {}
  /// Something that is picked up near the edge doesn't begin to scroll at once.
  private var hasLeft = false

  /// - Parameter depth: How far the pointer is in the zone at the edge, up to 1 at the edge itself.
  func start(depth: @escaping () -> CGFloat, _ pull: @escaping () -> Void) {
    stop()
    (self.depth, self.pull) = (depth, pull)
    hasLeft = depth() == 0
    let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.look() }
    }
    // Also while the button is down, when ordinary timers wait.
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  private func look() {
    let depth = depth()
    if depth == 0 || depth >= 1 { hasLeft = true }
    if depth > 0, hasLeft { pull() }
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    (depth, pull) = ({ 0 }, {})
  }
}

extension DeskController {
  private static let reach: CGFloat = 56

  /// Scrolls along with what is held, if that goes anywhere.
  func pullAtEdge() {
    edge.start { [weak self] in
      guard let self, let place = self.heldPlace else { return 0 }
      let depth = self.depth(at: place)
      return max(abs(depth.x), abs(depth.y))
    } _: { [weak self] in
      guard let self, let place = self.heldPlace, self.gesture?.scrollsAlong == true else { return }
      self.scrollNearEdge(at: place)
    }
  }

  /// From the top left of what is seen.
  private var heldPlace: CGPoint? {
    guard let event = held?.event else { return nil }
    let place = view.convert(event.locationInWindow, from: nil)
    return CGPoint(x: place.x - origin.x, y: place.y - origin.y)
  }

  /// How far a place is in the zone at each edge: 0 outside of it, and 1 at the edge or beyond.
  /// Negative at the top and at the left.
  private func depth(at place: CGPoint) -> CGPoint {
    func depth(_ place: CGFloat, _ room: CGFloat) -> CGFloat {
      let (before, after) = (Self.reach - place, place - (room - Self.reach))
      return before > 0 ? -min(before / Self.reach, 1) : min(max(after / Self.reach, 0), 1)
    }
    // Where the paper ends that is seen, and not where the window does.
    return CGPoint(
      x: isWide ? depth(place.x, layout.marginLeft(scrolled: origin.x)) : 0,
      y: depth(place.y, viewport.height))
  }

  /// Scrolls while something is held near an edge of the window, faster the nearer it is. `place` is
  /// from the top left of what is seen.
  func scrollNearEdge(at place: CGPoint) {
    settleLead()
    let now = ProcessInfo.processInfo.systemUptime
    defer { lastEdgeStep = now }
    let depth = depth(at: place)
    guard depth != .zero else { return }
    // After a pause it goes on from where it is, and doesn't make up for the time.
    let step = 900 * CGFloat(min(now - lastEdgeStep, 0.05))
    let end = within(
      CGPoint(
        x: origin.x + step * depth.x * abs(depth.x), y: origin.y + step * depth.y * abs(depth.y)))
    // At the end of the document nothing scrolls, and the page that is worked on stays the one.
    guard end != origin else { return }
    userScrolls()
    scroll(to: end)
  }
}
