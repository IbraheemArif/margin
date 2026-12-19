import AppKit
import MarginUI

/// Two fingers on the trackpad, from when they touch down until they are lifted.
struct Pinch {
  var zoom: CGFloat
  /// The place on the paper that was under the fingers when they touched down. While the paper is
  /// narrower than the window it stays in the middle, and after that it has to come back here.
  var anchor: DeskController.Anchor?
  /// Of the last report, to tell one turn of a wheel from the next.
  var time: TimeInterval = 0

  /// Beyond the smallest and largest size it gives way less and less, and goes back when let go.
  static func stretched(_ zoom: CGFloat) -> CGFloat {
    let (low, high) = (CGFloat(ZoomScale.range.lowerBound), CGFloat(ZoomScale.range.upperBound))
    if zoom > high { return high * (1 + 0.18 * (1 - high / zoom)) }
    if zoom < low { return low * (1 - 0.18 * (1 - zoom / low)) }
    return zoom
  }
}

extension DeskController {
  // MARK: From the bar and the menu

  public func setZoom(_ zoom: Double, isGentle: Bool = false) {
    let middle = CGPoint(x: place.paperMiddle, y: viewport.height / 2)
    self.zoom(to: CGFloat(ZoomScale.clamped(zoom)), around: middle, isGentle: isGentle)
  }

  public func stepZoom(up: Bool) {
    setZoom(ZoomScale.stepped(Double(layout.zoom), up: up), isGentle: true)
  }

  public func fit(_ fit: ZoomFit) { fit == .width ? follow(.width) : follow(.page) }

  /// Takes a size that goes with the window from now on.
  func follow(_ rule: ZoomRule, around point: CGPoint? = nil) {
    let widest = model.packet.pages.map(\.size.width).max() ?? 612
    let page = model.currentPage.flatMap { model.page($0) }?.size ?? .zero
    let zoom = rule.zoom(widest: widest, page: page, viewport: viewport)
    self.zoom(
      to: zoom, around: point ?? CGPoint(x: place.paperMiddle, y: viewport.height / 3),
      isGentle: true
    ) { [weak self] in
      guard let self else { return }
      self.rule = rule
      if rule == .page, let current = self.model.currentPage, let sheet = self.sheet(of: current) {
        self.scroll(
          to: CGPoint(x: self.origin.x, y: sheet.frame.midY - self.viewport.height / 2))
      }
    }
  }

  // MARK: With the trackpad

  func magnify(_ event: NSEvent) {
    switch event.phase {
    case .began, .mayBegin:
      glider.stop()
      pinch = Pinch(zoom: layout.zoom, anchor: anchor(at: seen(event)))
    case .ended, .cancelled:
      endPinch(around: seen(event))
      return
    default: break
    }
    var pinch = pinch ?? Pinch(zoom: layout.zoom, anchor: anchor(at: seen(event)))
    pinch.zoom *= 1 + event.magnification
    pinch.anchor?.seen = seen(event)
    self.pinch = pinch
    zoom(to: Pinch.stretched(pinch.zoom), keeping: pinch.anchor)
  }

  private func endPinch(around point: CGPoint) {
    let anchor = pinch?.anchor ?? anchor(at: point)
    pinch = nil
    let zoom = CGFloat(ZoomScale.clamped(Double(layout.zoom)))
    if zoom != layout.zoom { self.zoom(to: zoom, keeping: anchor, isGentle: true) }
    settleSoon()
  }

  func zoom(withScroll event: NSEvent) {
    // What is left of a scroll after the fingers were lifted must not go on zooming.
    guard event.momentumPhase.isEmpty else { return }
    glider.stop()
    let steps =
      event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 100 : event.scrollingDeltaY / 8
    guard steps != 0 else { return }
    let zoom = ZoomScale.clamped(Double(layout.zoom) * exp(Double(min(max(steps, -0.5), 0.5))))
    let point = seen(event)
    let goesOn = wheel.map { turn in
      event.timestamp - turn.time < 0.4
        && turn.anchor.map { hypot($0.seen.x - point.x, $0.seen.y - point.y) < 3 } == true
    }
    if goesOn != true { wheel = Pinch(zoom: layout.zoom, anchor: anchor(at: point)) }
    wheel?.time = event.timestamp
    self.zoom(to: CGFloat(zoom), keeping: wheel?.anchor)
  }

  /// A double tap with two fingers fits the width, and from there the whole page.
  func smartMagnify(_ event: NSEvent) {
    let widest = model.packet.pages.map(\.size.width).max() ?? 612
    let fit = ZoomRule.width.zoom(widest: widest, page: .zero, viewport: viewport)
    follow(abs(layout.zoom - fit) < 0.005 ? .page : .width, around: seen(event))
  }

  private func seen(_ event: NSEvent) -> CGPoint {
    let point = view.convert(event.locationInWindow, from: nil)
    return CGPoint(x: point.x - origin.x, y: point.y - origin.y)
  }

  // MARK: Doing it

  /// Shows the pages at another size, with the paper under `point` staying where it is.
  ///
  /// - Parameter point: From the top left of what is seen.
  func zoom(
    to zoom: CGFloat, around point: CGPoint, isGentle: Bool = false,
    then finish: @escaping () -> Void = {}
  ) {
    self.zoom(to: zoom, keeping: anchor(at: point), isGentle: isGentle, then: finish)
  }

  private func zoom(
    to zoom: CGFloat, keeping anchor: Anchor?, isGentle: Bool = false,
    then finish: @escaping () -> Void = {}
  ) {
    rule = .fixed(zoom)
    guard let anchor else { return finish() }
    guard isGentle, !Glide.reducesMotion, abs(zoom - layout.zoom) > 0.001 else {
      show(zoom, keeping: anchor)
      return finish()
    }
    // The glider carries a point. Here it carries a single number, on a scale where doubling always
    // takes as long.
    let end = CGPoint(x: log2(zoom) * 1000, y: 0)
    glider.go(
      .size, from: CGPoint(x: log2(layout.zoom) * 1000, y: 0), to: end,
      seconds: Motion.slip.seconds, on: view.window?.screen
    ) { [weak self] place in
      let isDone = place == end
      self?.show(isDone ? zoom : pow(2, place.x / 1000), keeping: anchor)
      if isDone { finish() }
    }
  }

  private func show(_ zoom: CGFloat, keeping anchor: Anchor) {
    let pages = model.packet.pages.map { (id: $0.id, size: $0.size) }
    let next = DeskLayout(pages: pages, zoom: zoom, viewport: viewport, pixels: pixels)
    guard next != layout else { return }
    lay(out: next, keeping: anchor, moves: false)
    showVisible(isResting: false)
    settleSoon()
    overlay.update(self)
    typing.place()
    follow()
  }
}
