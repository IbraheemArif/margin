import AppKit
import MarginCore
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

/// How the pages were seen one after another, until they are again.
struct UsualView {
  let rule: ZoomRule
  let page: Page.ID?
  /// Nil at the very top.
  let anchor: DeskController.Anchor?
}

/// The number in the bar, from when it begins to be dragged until the button is let go.
struct SizeDrag {
  /// How the pages lay before, to go back there.
  let rule: ZoomRule
  let zoom: CGFloat
  let origin: CGPoint
  /// The place in the middle of the window, which comes back there after sizes at which it can't be.
  let anchor: DeskController.Anchor?
  /// Escape was pressed, and the rest of the drag does nothing.
  var isCalledOff = false
}

extension DeskController {
  // MARK: From the bar and the menu

  /// Takes a size that someone chose. The pages glide to it, wherever it was chosen.
  public func show(_ choice: ZoomChoice) {
    model.leaveGrid()
    settleLead()
    takeOver(size: true)
    switch choice {
    case .width: follow(.width)
    case .page: follow(.page)
    case .window: follow(.comfortable)
    case .size(let zoom): setZoom(zoom, isGentle: true)
    case .larger: setZoom(ZoomScale.stepped(Double(zoomGoal), up: true), isGentle: true)
    case .smaller: setZoom(ZoomScale.stepped(Double(zoomGoal), up: false), isGentle: true)
    }
  }

  /// Whether the pages fit the window, for the ticks in the menus.
  var fitted: ZoomChoice? {
    switch rule {
    case .width: .width
    case .page: .page
    case .comfortable, .fixed: nil
    }
  }

  public func setZoom(_ zoom: Double, isGentle: Bool = false) {
    settleLead()
    takeOver(size: true)
    // It is there at once, so a way to another size is over as well.
    if !isGentle { finishFlight() }
    self.zoom(
      to: .fixed(CGFloat(ZoomScale.clamped(zoom))), keeping: anchor(at: middle), isGentle: isGentle)
  }

  private var middle: CGPoint { CGPoint(x: place.paperMiddle, y: viewport.height / 2) }

  var isZooming: Bool { glider.isMoving && glider.purpose == .size }

  /// The size the pages have, or will have in a moment. Steps count from here, so that each of them
  /// counts.
  var zoomGoal: CGFloat { isZooming ? zoom(by: rule) : layout.zoom }

  /// Lays this many pages side by side, as large as they fit, and stays at the page that is being read.
  func show(columns: Int) {
    guard model.columns != columns || model.isPaged else { return }
    if columns == 1 { return showAsBefore() }
    layPages(columns: columns, isPaged: false, as: .width)
  }

  /// The pages lie in another way, and the one that is read stays in view.
  func layPages(columns: Int, isPaged: Bool, as rule: ZoomRule) {
    if model.columns == 1, !model.isPaged {
      usualView = UsualView(rule: self.rule, page: model.currentPage, anchor: anchorForChange(from: resting))
    }
    settleLead()
    let page = model.currentPage
    (model.columns, model.isPaged, self.rule) = (columns, isPaged, rule)
    glider.stop()
    lay(out: makeLayout(zoom: zoom(by: rule)), keeping: nil, moves: false)
    if let page { reveal(page, nil, isGentle: false) }
    showVisible()
    handChanged()
  }

  /// One page after another again, as large as they were. Whoever went to no other page finds the same lines in the same
  /// place.
  func showAsBefore() {
    let before = usualView
    let page = model.currentPage
    let size = before?.rule ?? .comfortable
    layPages(columns: 1, isPaged: false, as: size)
    guard let before, before.page == page else { return }
    if let anchor = before.anchor {
      if layout.index(of: anchor.page) != nil { lay(out: layout, keeping: anchor, moves: false) }
    } else {
      scroll(to: startingPoint)
    }
    showVisible()
  }

  /// Takes a size that goes with the window from now on.
  func follow(_ rule: ZoomRule, around point: CGPoint? = nil) {
    if rule == .page, let sheet = model.currentPage.flatMap({ sheet(of: $0) }) {
      // The whole page is in the middle when it has its size.
      let centre = CGPoint(x: sheet.frame.midX, y: sheet.frame.midY)
      let anchor = Anchor(
        page: sheet.id, point: sheet.onPage(centre),
        seen: CGPoint(x: centre.x - origin.x, y: centre.y - origin.y))
      zoom(to: rule, keeping: anchor, arrivingAt: viewport.height / 2, isGentle: true)
    } else {
      let point = point ?? CGPoint(x: place.paperMiddle, y: viewport.height / 3)
      zoom(to: rule, keeping: anchor(at: point), isGentle: true)
    }
  }

  // MARK: With the number in the bar

  /// Follows the hand that drags the number.
  func dragSize(to zoom: Double) {
    if sizeDrag == nil {
      model.leaveGrid()
      takeOver(size: true)
      stopFlight(whateverItIs: true)
      breakOff()
      sizeDrag = SizeDrag(
        rule: rule, zoom: layout.zoom, origin: origin, anchor: anchor(at: middle))
    }
    guard let sizeDrag, !sizeDrag.isCalledOff else { return }
    self.zoom(to: .fixed(CGFloat(ZoomScale.clamped(zoom))), keeping: sizeDrag.anchor, leads: true)
  }

  func endSizeDrag() {
    settleLead()
    sizeDrag = nil
  }

  /// Puts the pages back as they were. Returns false if the number isn't being dragged.
  func callOffSizeDrag() -> Bool {
    guard let drag = sizeDrag, !drag.isCalledOff else { return false }
    sizeDrag?.isCalledOff = true
    zoom(to: .fixed(drag.zoom), keeping: drag.anchor)
    rule = drag.rule
    scroll(to: drag.origin)
    return true
  }

  // MARK: With the trackpad

  func magnify(_ event: NSEvent) {
    // Fingers that only lie on the trackpad stop what moves by itself. Once they move, the size is theirs.
    if event.phase == .began || event.magnification != 0 { takeOver(size: true) } else { stopFlight() }
    switch event.phase {
    case .began, .mayBegin:
      // The fingers have it now, at whatever size it is.
      stopFlight(whateverItIs: true)
      settleLead()
      if isZooming { rule = .fixed(layout.zoom) }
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
    zoom(to: .fixed(Pinch.stretched(pinch.zoom)), keeping: pinch.anchor, leads: true)
  }

  private func endPinch(around point: CGPoint) {
    // The fingers are lifted, and the desk is laid out as it is seen.
    settleLead()
    let anchor = pinch?.anchor ?? anchor(at: point)
    pinch = nil
    let zoom = CGFloat(ZoomScale.clamped(Double(layout.zoom)))
    if zoom != layout.zoom { self.zoom(to: .fixed(zoom), keeping: anchor, isGentle: true) }
    settleSoon()
  }

  /// Six steps of a mouse wheel make the pages twice as large.
  private static let wheelZoom: CGFloat = pow(2, 1.0 / 6)

  func zoom(withScroll event: NSEvent) {
    let way = event.scrollingDeltaY
    // What is left of a scroll after the fingers were lifted must not go on zooming.
    guard event.momentumPhase.isEmpty, way != 0 else {
      if event.phase == .ended || event.phase == .cancelled { settleLead() }
      return
    }
    takeOver(size: true)
    // Fingers move the size themselves. A wheel goes round in steps, and macOS says more of them for
    // one that is turned quickly. Here each is as large as the last, and the pages glide there.
    let isWheel = !event.hasPreciseScrollingDeltas
    let start = isWheel ? zoomGoal : zoomNow
    let point = seen(event)
    let goesOn =
      wheel.map { turn in
        event.timestamp - turn.time < 0.4
          && turn.anchor.map { hypot($0.seen.x - point.x, $0.seen.y - point.y) < 3 } == true
      } ?? false
    if !isWheel || !goesOn { glider.stop() }
    if !goesOn {
      // Another place under the pointer: where that is on the paper is asked of the desk as it lies.
      if !isWheel { stopFlight(whateverItIs: true) }
      settleLead()
      wheel = Pinch(zoom: layout.zoom, anchor: anchor(at: point))
    }
    wheel?.time = event.timestamp
    let factor =
      isWheel ? (way > 0 ? Self.wheelZoom : 1 / Self.wheelZoom) : exp(min(max(way / 100, -0.5), 0.5))
    zoom(
      to: .fixed(CGFloat(ZoomScale.clamped(Double(start * factor)))), keeping: wheel?.anchor,
      isGentle: isWheel, leads: !isWheel)
  }

  /// A double tap with two fingers fits the width, and from there the whole page.
  func smartMagnify(_ event: NSEvent) {
    settleLead()
    takeOver(size: true)
    let isFitted = abs(layout.zoom - zoom(by: .width)) < 0.005
    follow(isFitted ? .page : .width, around: seen(event))
  }

  private func seen(_ event: NSEvent) -> CGPoint {
    let point = view.convert(event.locationInWindow, from: nil)
    return CGPoint(x: point.x - origin.x, y: point.y - origin.y)
  }

  // MARK: Doing it

  /// Shows the pages at another size, with the paper at the anchor staying where it is.
  ///
  /// - Parameter height: Where the anchor is in the end, from the top of what is seen, if not where it is
  ///   now. The size and the place arrive together.
  private func zoom(
    to rule: ZoomRule, keeping anchor: Anchor?, arrivingAt height: CGFloat? = nil,
    isGentle: Bool = false, leads: Bool = false
  ) {
    self.rule = rule
    guard var anchor else { return }
    // Fingers may pull it a little further than it stays.
    let zoom = if case .fixed(let zoom) = rule { zoom } else { zoom(by: rule) }
    let height = height ?? anchor.seen.y
    // A hand leads: every report only changes how the desk is seen, and it is laid out once the hand rests. Whatever is
    // held meanwhile has to stay under the pointer, and then the desk is laid out with every report.
    if leads, !isHeld {
      glider.stop()
      anchor.seen.y = height
      return lead(zoom, keeping: anchor)
    }
    settleLead()
    let isThere = abs(zoom - layout.zoom) < 0.001 && abs(height - anchor.seen.y) < 0.5
    guard isGentle, !Glide.reducesMotion, !isThere else {
      // A glide to somewhere ends as well: it leads to a place among pages of another size.
      if isZooming || !isThere { glider.stop() }
      anchor.seen.y = height
      return show(zoom, keeping: anchor)
    }
    // The desk is laid out at that size at once, and is seen coming from where it was. A step that follows on the way
    // goes on from the place and the speed there are.
    let next = makeLayout(zoom: zoom)
    guard let there = next.index(of: anchor.page).map({ next.sheets[$0].onDesk(anchor.point) }) else {
      anchor.seen.y = height
      return show(zoom, keeping: anchor)
    }
    glider.stop()
    glide(
      to: next, at: CGPoint(x: anchor.staysAcross ? resting.x : there.x - anchor.seen.x, y: there.y - height),
      around: anchor.page, level: anchor.point.y, keepsSize: true, step: true, seconds: Motion.slip.seconds)
  }

  func show(_ zoom: CGFloat, keeping anchor: Anchor) {
    lay(out: makeLayout(zoom: zoom), keeping: anchor, moves: false)
    showVisible(isResting: false)
    settleSoon()
    overlay.update(self)
    typing.place()
    followPointer()
    showLens()
  }
}
