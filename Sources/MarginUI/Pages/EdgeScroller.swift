import AppKit
import SwiftUI

/// Scrolls a list while something is held near its top or bottom edge, faster the nearer it is.
@MainActor
package final class EdgeScroller {
  weak var view: NSView?
  private var timer: Timer?
  private var last = ContinuousClock.now
  private var speed: CGFloat = 0
  private var moved: () -> Void = {}
  private var wheel: (any NSObjectProtocol)?

  private static let reach: CGFloat = 56
  private static let fastest: CGFloat = 900

  package init() {}

  private var scrollView: NSScrollView? { view?.enclosingScrollView }

  package var offset: CGFloat { scrollView?.contentView.bounds.minY ?? 0 }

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

  static func speed(at y: CGFloat, height: CGFloat) -> CGFloat {
    let above = reach - y
    let below = y - (height - reach)
    if above > 0 { return -fastest * pow(min(above / reach, 1), 2) }
    if below > 0 { return fastest * pow(min(below / reach, 1), 2) }
    return 0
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
