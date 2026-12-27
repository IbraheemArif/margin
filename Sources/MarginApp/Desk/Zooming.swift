import AppKit
import MarginCore
import MarginUI

/// Two fingers on the trackpad, from when they touch down until they are lifted.
struct Pinch {
  /// Of the last report.
  var time: TimeInterval

  /// After this long without a report, what doesn't say when it is over is over, and something else is meant.
  static let silence: TimeInterval = 0.25

  /// Beyond the smallest and largest size it gives way less and less, and goes back when let go.
  static func stretched(_ zoom: CGFloat) -> CGFloat {
    let (low, high) = (CGFloat(ZoomScale.range.lowerBound), CGFloat(ZoomScale.range.upperBound))
    if zoom > high { return high * (1 + 0.18 * (1 - high / zoom)) }
    if zoom < low { return low * (1 - 0.18 * (1 - zoom / low)) }
    return zoom
  }

  /// The way back: how far somebody has pulled the pages that are seen this large.
  static func pulled(for zoom: CGFloat) -> CGFloat {
    let (low, high) = (CGFloat(ZoomScale.range.lowerBound), CGFloat(ZoomScale.range.upperBound))
    if zoom > high { return high / max(1 - (zoom / high - 1) / 0.18, 0.001) }
    if zoom < low { return low * max(1 - (1 - zoom / low) / 0.18, 0.001) }
    return zoom
  }
}

/// A wheel that is turned with Command, for as long as one step follows the other at the same place.
struct WheelTurn {
  /// What was under the pointer at the first of them.
  let anchor: DeskController.Anchor
  /// Of the last step.
  var time: TimeInterval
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

  var middle: CGPoint { CGPoint(x: place.paperMiddle, y: viewport.height / 2) }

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
    settleLead()
    if model.columns == 1, !model.isPaged {
      usualView = UsualView(rule: self.rule, page: model.currentPage, anchor: anchorForChange(from: resting))
    }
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
    guard let sizeDrag, !sizeDrag.isCalledOff, let anchor = sizeDrag.anchor else { return }
    // The bar passes on what the number says, and not when the pointer said it.
    let now = CACurrentMediaTime()
    let event = NSApplication.shared.currentEvent
    let time = event?.type == .leftMouseDragged ? event?.timestamp ?? now : now
    let said = abs(now - time) < 0.1 ? time : now
    if leader == nil { takeHold(at: anchor.seen, keeping: anchor, said - HandReports.least) }
    follow(to: CGFloat(ZoomScale.clamped(zoom)), at: anchor.seen, said)
  }

  func endSizeDrag() {
    letGo()
    sizeDrag = nil
  }

  /// Puts the pages back as they were. Returns false if the number isn't being dragged.
  func callOffSizeDrag() -> Bool {
    guard let drag = sizeDrag, !drag.isCalledOff else { return false }
    sizeDrag?.isCalledOff = true
    // Nearly always nothing was laid out since, and the desk only has to be seen as it is.
    forgetHand()
    dropLead()
    if layout.zoom != drag.zoom { zoom(to: .fixed(drag.zoom), keeping: drag.anchor) }
    rule = drag.rule
    scroll(to: drag.origin)
    updatePlace()
    showVisible()
    return true
  }

  // MARK: With the trackpad

  func magnify(_ event: NSEvent) {
    // Fingers that only lie on the trackpad stop what moves by itself. Once they move, the size is theirs.
    if event.phase == .began || event.magnification != 0 { takeOver(size: true) } else { stopFlight() }
    let (place, time) = (seen(event), event.timestamp)
    let isLifted = event.phase == .ended || event.phase == .cancelled
    // Not everything that pinches says when it begins and ends.
    let isSilent = event.phase.isEmpty
    pinch = isLifted || isSilent ? nil : Pinch(time: time)
    if event.phase == .began || event.phase == .mayBegin {
      // The fingers have it now, at whatever size it is.
      takeHold(at: place, time)
    } else if leader == nil, !isLifted {
      // Something else has come between, such as a press, and they go on from there.
      takeHold(at: place, time - HandReports.least)
    }
    if let leader {
      let pulled = leader.pulled * (1 + event.magnification)
      self.leader?.pulled = pulled
      follow(to: Pinch.stretched(pulled), at: place, time)
    }
    if isLifted { letGo() } else if isSilent { letGoSoon() }
  }

  /// Six steps of a mouse wheel make the pages twice as large.
  private static let wheelZoom: CGFloat = pow(2, 1.0 / 6)

  func zoom(withScroll event: NSEvent) {
    // What is left of a scroll after the fingers were lifted must not go on zooming.
    guard event.momentumPhase.isEmpty, !belongsToPinch(event) else { return }
    guard event.hasPreciseScrollingDeltas else { return zoom(withWheel: event) }
    let (way, place, time) = (event.scrollingDeltaY, seen(event), event.timestamp)
    slides = !event.phase.isEmpty
    if way != 0 {
      takeOver(size: true)
      // At another place under the pointer, that is what stays under it from now on.
      let isSame = reports.newest.map { hypot($0.place.x - place.x, $0.place.y - place.y) < 3 } == true
      if event.phase == .began {
        takeHold(at: place, time)
      } else if leader == nil || leader?.isLifted == true || !isSame {
        takeHold(at: place, time - HandReports.least)
      }
    }
    if let leader {
      // Fingers that go sideways, or nowhere, are still there.
      let pulled = CGFloat(ZoomScale.clamped(Double(leader.pulled * exp(min(max(way / 100, -0.5), 0.5)))))
      self.leader?.pulled = pulled
      follow(to: pulled, at: reports.newest?.place ?? place, time)
    }
    if event.phase == .ended || event.phase == .cancelled { return letGo() }
    if event.phase.isEmpty { letGoSoon() }
  }

  /// A wheel goes round in steps, and macOS says more of them for one that is turned quickly. Here each is as large as
  /// the last, and the pages glide there.
  private func zoom(withWheel event: NSEvent) {
    let way = event.scrollingDeltaY
    guard way != 0 else { return }
    takeOver(size: true)
    settleLead()
    let start = zoomGoal
    let point = seen(event)
    let goesOn =
      wheel.map { turn in
        event.timestamp - turn.time < 0.4 && hypot(turn.anchor.seen.x - point.x, turn.anchor.seen.y - point.y) < 3
      } ?? false
    if !goesOn {
      glider.stop()
      wheel = anchor(at: point).map { WheelTurn(anchor: $0, time: event.timestamp) }
    }
    wheel?.time = event.timestamp
    zoom(
      to: .fixed(CGFloat(ZoomScale.clamped(Double(start * (way > 0 ? Self.wheelZoom : 1 / Self.wheelZoom))))),
      keeping: wheel?.anchor, isGentle: true)
  }

  // MARK: What isn't a scroll

  /// Whether a scroll belongs to fingers that change the size of the pages, and moves nothing: Command was let go before
  /// they were lifted, or it runs on after that.
  func belongsToZooming(_ event: NSEvent) -> Bool {
    if belongsToPinch(event) { return event.scrolls }
    if event.phase == .began || event.phase == .mayBegin { slides = false }
    guard slides else { return false }
    if event.phase == .ended || event.phase == .cancelled { letGo() }
    // Without Command they scroll from here on.
    if event.scrolls, event.momentumPhase.isEmpty { slides = false }
    return slides
  }

  /// Two fingers that turn out to pinch may have begun a scroll before. The Mac calls that off, and what is still said of
  /// it isn't meant: the next report of the pinch would take it back.
  private func belongsToPinch(_ event: NSEvent) -> Bool {
    guard let pinch, leader != nil, event.phase != .began else { return false }
    return !event.scrolls || event.timestamp - pinch.time < Pinch.silence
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
  func zoom(
    to rule: ZoomRule, keeping anchor: Anchor?, arrivingAt height: CGFloat? = nil, isGentle: Bool = false
  ) {
    settleLead()
    self.rule = rule
    guard var anchor else { return }
    let zoom = if case .fixed(let zoom) = rule { zoom } else { zoom(by: rule) }
    let height = height ?? anchor.seen.y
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

extension NSEvent {
  /// Whether it moves anything. Fingers that touch down, rest or are lifted say so with a scroll by nothing.
  var scrolls: Bool { scrollingDeltaX != 0 || scrollingDeltaY != 0 }
}
