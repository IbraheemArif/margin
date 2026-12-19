import AppKit
import SwiftUI

/// Scrolls a list while something is held near its top or bottom edge, faster the nearer it is.
@MainActor
final class EdgeScroller {
  fileprivate weak var view: NSView?
  private var timer: Timer?
  private var last = ContinuousClock.now
  private var speed: CGFloat = 0
  private var moved: () -> Void = {}

  private static let reach: CGFloat = 56
  private static let fastest: CGFloat = 900

  private var scrollView: NSScrollView? { view?.enclosingScrollView }

  var offset: CGFloat { scrollView?.contentView.bounds.minY ?? 0 }

  /// - Parameter moved: Called after every step, because the pointer is now over something else.
  func follow(_ y: CGFloat, height: CGFloat, moved: @escaping () -> Void) {
    speed = Self.speed(at: y, height: height)
    self.moved = moved
    // One timer for the whole drag. Starting it again with every report would never let it take a step.
    guard speed != 0, timer == nil else { return }
    last = .now
    let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.step() }
    }
    // Also while the mouse button is down, when the ordinary timers wait.
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    speed = 0
    moved = {}
  }

  private func step() {
    let now = ContinuousClock.now
    let seconds = CGFloat((now - last) / .seconds(1))
    last = now
    // After a pause it goes on from where it is, and doesn't make up for the time.
    if speed != 0, scroll(by: speed * min(seconds, 0.05)) { moved() }
  }

  static func speed(at y: CGFloat, height: CGFloat) -> CGFloat {
    let above = reach - y
    let below = y - (height - reach)
    if above > 0 { return -fastest * pow(min(above / reach, 1), 2) }
    if below > 0 { return fastest * pow(min(below / reach, 1), 2) }
    return 0
  }

  private func scroll(by distance: CGFloat) -> Bool {
    guard let scrollView, let document = scrollView.documentView else { return false }
    let clip = scrollView.contentView
    let furthest = max(0, document.frame.height - clip.bounds.height)
    let next = min(max(clip.bounds.minY + distance, 0), furthest)
    guard next != clip.bounds.minY else { return false }
    clip.scroll(to: NSPoint(x: clip.bounds.minX, y: next))
    scrollView.reflectScrolledClipView(clip)
    return true
  }
}

struct EdgeScrollerView: NSViewRepresentable {
  let scroller: EdgeScroller

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    scroller.view = view
    return view
  }

  func updateNSView(_ view: NSView, context: Context) { scroller.view = view }
}
