import AppKit
import SwiftUI

/// Scrolls a list while something is held near its top or bottom edge, faster the nearer it is.
@MainActor
package final class EdgeScroller {
  weak var view: NSView?
  private var timer: Timer?
  private var gliding: Timer?
  private var way: Way?

  /// From one place in the list to another.
  private struct Way {
    let began: ContinuousClock.Instant
    let start: CGFloat
    let end: CGFloat
    /// Where it was put last. If it is somewhere else, somebody has scrolled.
    var last: CGFloat
  }
  private var last = ContinuousClock.now
  private var speed: CGFloat = 0
  private var moved: () -> Void = {}
  private var wheel: (any NSObjectProtocol)?

  private static let reach: CGFloat = 56
  private static let fastest: CGFloat = 900

  package init() {}

  private var scrollView: NSScrollView? { view?.enclosingScrollView }

  package var offset: CGFloat { scrollView?.contentView.bounds.minY ?? 0 }

  /// Whether it is on its way to something. Not for something held near an edge.
  var isGliding: Bool { way != nil }

  /// - Parameter moved: Called whenever the list has scrolled, also by a wheel, because the pointer is now over
  ///   something else.
  package func follow(_ y: CGFloat, height: CGFloat, moved: @escaping () -> Void) {
    speed = Self.speed(at: y, height: height)
    self.moved = moved
    if wheel == nil, let clip = scrollView?.contentView {
      clip.postsBoundsChangedNotifications = true
      wheel = NotificationCenter.default.addObserver(
        forName: NSView.boundsDidChangeNotification, object: clip, queue: nil
      ) { [weak self] _ in MainActor.assumeIsolated { self?.moved() } }
    }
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

  package func stop() {
    timer?.invalidate()
    timer = nil
    speed = 0
    moved = {}
    if let wheel { NotificationCenter.default.removeObserver(wheel) }
    wheel = nil
  }

  private func step() {
    let now = ContinuousClock.now
    let seconds = CGFloat((now - last) / .seconds(1))
    last = now
    // After a pause it goes on from where it is, and doesn't make up for the time.
    if speed != 0 { scroll(by: speed * min(seconds, 0.05)) }
  }

  /// Scrolls only as far as it must until something in the list can be seen, and not at all when it can be already.
  ///
  /// - Parameter glides: Whoever scrolls meanwhile has the list from there on.
  package func reveal(from top: CGFloat, to bottom: CGFloat, glides: Bool) {
    guard let scrollView, let document = scrollView.documentView else { return }
    stopGliding()
    let view = scrollView.contentView.bounds
    let wanted = top < view.minY ? top : bottom > view.maxY ? min(top, bottom - view.height) : view.minY
    let end = min(max(wanted, 0), max(0, document.frame.height - view.height))
    guard end != view.minY else { return }
    guard glides else { return scroll(by: end - view.minY) }
    way = Way(began: .now, start: view.minY, end: end, last: view.minY)
    let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.glide() }
    }
    RunLoop.main.add(timer, forMode: .common)
    gliding = timer
  }

  private func glide() {
    guard var way, abs(offset - way.last) < 1 else { return stopGliding() }
    let share = Motion.travel.progress(after: (ContinuousClock.now - way.began) / .seconds(1))
    scroll(by: way.start + (way.end - way.start) * share - offset)
    way.last = offset
    self.way = way
    if share == 1 { stopGliding() }
  }

  private func stopGliding() {
    gliding?.invalidate()
    (gliding, way) = (nil, nil)
  }

  static func speed(at y: CGFloat, height: CGFloat) -> CGFloat {
    let above = reach - y
    let below = y - (height - reach)
    if above > 0 { return -fastest * pow(min(above / reach, 1), 2) }
    if below > 0 { return fastest * pow(min(below / reach, 1), 2) }
    return 0
  }

  /// Puts the list where it was before.
  package func goBack(to offset: CGFloat) {
    stopGliding()
    scroll(by: offset - self.offset)
  }

  private func scroll(by distance: CGFloat) {
    guard let scrollView, let document = scrollView.documentView else { return }
    let clip = scrollView.contentView
    let furthest = max(0, document.frame.height - clip.bounds.height)
    let next = min(max(clip.bounds.minY + distance, 0), furthest)
    guard next != clip.bounds.minY else { return }
    clip.scroll(to: NSPoint(x: clip.bounds.minX, y: next))
    scrollView.reflectScrolledClipView(clip)
  }
}

package struct EdgeScrollerView: NSViewRepresentable {
  private let scroller: EdgeScroller
  private let isNarrow: Bool

  /// - Parameter isNarrow: Where there is a bar all the time it takes less room.
  package init(scroller: EdgeScroller, isNarrow: Bool = false) { (self.scroller, self.isNarrow) = (scroller, isNarrow) }

  package func makeNSView(context: Context) -> NSView {
    let view = InList()
    view.isNarrow = isNarrow
    scroller.view = view
    return view
  }

  package func updateNSView(_ view: NSView, context: Context) { scroller.view = view }

  private final class InList: NSView {
    var isNarrow = false

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if isNarrow { enclosingScrollView?.verticalScroller?.controlSize = .small }
    }
  }
}
