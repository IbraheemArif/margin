import AppKit
import MarginCore
import MarginUI
import QuartzCore

/// A hand that leads the size of the pages: two fingers on the trackpad, fingers with Command, or the number in the bar
/// being dragged. It leads from when it takes hold until the desk is laid out as it left it.
///
/// What it says is only collected. With each picture of the screen the paper is shown where the hand was a moment before.
/// Fingers that rest have not let go, however long they do: nothing is laid out until they are lifted, or until something
/// else needs the desk as it is seen, such as a press or a key.
struct Leader {
  /// The place on the paper that stays under it. Where that is now, the reports say.
  let anchor: DeskController.Anchor
  /// As large as it has pulled the pages. Beyond the smallest and the largest size they give way less and less.
  var pulled: CGFloat
  /// It has let go, and the paper goes the last bit of the way.
  var isLifted = false
  /// When it said something last.
  var heardAt = CACurrentMediaTime()
  /// What it found, and what was shown last of what it said since.
  let found: HandReports.Said
  var shown: HandReports.Said

  /// Nobody holds their fingers still for so long, in seconds. The Mac can forget to say that they were lifted.
  static let patience: TimeInterval = 20

  init(anchor: DeskController.Anchor, pulled: CGFloat, found: HandReports.Said) {
    (self.anchor, self.pulled, self.found, shown) = (anchor, pulled, found, found)
  }
}

/// What is seen while a hand leads. The desk stays laid out as it was, and the pages on it are seen under one transform,
/// which is nearly all that a picture on the way changes.
struct Lead {
  /// How the desk will be laid out, and where it will be scrolled to. What is seen is exactly that.
  let next: DeskLayout
  let end: CGPoint
  /// How much larger the pages are seen than they are laid out, and where the top left of the desk is seen.
  let larger: CGFloat
  let shift: CGVector
  /// As much of the desk as has its pages on it. Only when more than that comes into sight are pages looked for again.
  var covered = CGRect.null
}

extension DeskController {
  /// How large the pages are seen, also while a hand leads their size.
  var zoomNow: CGFloat { lead?.next.zoom ?? layout.zoom }

  /// The desk as it is seen: laid out and scrolled like this, whether or not it has been laid out that way yet.
  var shown: (layout: DeskLayout, origin: CGPoint) { lead.map { ($0.next, $0.end) } ?? (layout, origin) }

  /// What is seen of the desk as it is laid out, also while it is seen larger or smaller than that.
  var seenOfDesk: CGRect {
    guard let lead else { return visible }
    return CGRect(
      x: (origin.x - lead.shift.dx) / lead.larger, y: (origin.y - lead.shift.dy) / lead.larger,
      width: viewport.width / lead.larger, height: viewport.height / lead.larger)
  }

  /// Where something on the desk as it is laid out is seen, on the desk as it lies under the window.
  func ledPlace(of frame: CGRect) -> CGRect {
    guard let lead else { return frame }
    return CGRect(
      x: lead.larger * frame.minX + lead.shift.dx, y: lead.larger * frame.minY + lead.shift.dy,
      width: lead.larger * frame.width, height: lead.larger * frame.height)
  }

  /// A page as it has to lie on the desk to be seen exactly where it will lie. Each of them is made of whole pixels, so
  /// the one transform that is right for the page under the hand can be more than a pixel off for the next one.
  func ledSheet(_ sheet: DeskLayout.Sheet) -> DeskLayout.Sheet {
    guard let lead, let there = lead.next.index(of: sheet.id).map({ lead.next.sheets[$0].frame }) else { return sheet }
    let frame = CGRect(
      x: (there.minX - lead.end.x + origin.x - lead.shift.dx) / lead.larger,
      y: (there.minY - lead.end.y + origin.y - lead.shift.dy) / lead.larger, width: there.width / lead.larger,
      height: there.height / lead.larger)
    return DeskLayout.Sheet(id: sheet.id, size: sheet.size, frame: frame)
  }

  /// Puts a page where it is seen.
  func place(_ layer: PageLayer, _ sheet: DeskLayout.Sheet) {
    guard let lead, let next = lead.next.index(of: sheet.id).map({ lead.next.sheets[$0] }) else {
      return layer.place(sheet)
    }
    layer.fit(next, in: ledSheet(sheet).frame)
  }

  // MARK: What the hand says

  /// A hand takes the pages as they are seen, at a place from the top left of that. If one has let go of them only just
  /// now it goes on from there, and nothing is laid out in between.
  ///
  /// - Parameter kept: What stays under it, if that isn't what is there now.
  func takeHold(at place: CGPoint, keeping kept: Anchor? = nil, _ time: TimeInterval) {
    // The view may still be on its way back from filling something in. It is back at once then.
    if closeUp != nil { model.hurry() }
    stopFlight(whateverItIs: true)
    if isZooming { rule = .fixed(layout.zoom) }
    glider.stop()
    handEnds?.cancel()
    showNewest()
    let pulled = leader?.pulled ?? Pinch.pulled(for: layout.zoom)
    guard let anchor = kept ?? anchor(at: place) else { return forgetHand() }
    let found = HandReports.Said(size: zoomNow, place: place)
    leader = Leader(anchor: anchor, pulled: pulled, found: found)
    reports.begin(found, at: time)
    // The screen needs a moment to say when it shows its pictures, so it is asked before the hand moves.
    leadBeat.go(on: view.window?.screen) { [weak self] in self?.leadBeats($0) }
  }

  /// The hand wants the pages this large, and is here now. The next pictures of the screen show it.
  func follow(to size: CGFloat, at place: CGPoint, _ time: TimeInterval) {
    guard leader != nil, let before = reports.newest else { return }
    let now = CACurrentMediaTime()
    leader?.heardAt = now
    reports.add(.init(size: size, place: place), at: time, heard: now)
    if size != before.size { rule = .fixed(size) }
  }

  /// The hand has let go.
  func letGo() {
    handEnds?.cancel()
    if leader == nil { layDown() } else { leader?.isLifted = true }
  }

  /// Some mice, and what scrolls by itself, never say that they are done. They are after a moment without a report.
  func letGoSoon() {
    handEnds?.cancel()
    let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.letGo() } }
    handEnds = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Pinch.silence, execute: work)
  }

  // MARK: What is seen of it

  /// The screen is about to show another picture.
  private func leadBeats(_ time: FrameTime) {
    guard let leader, let said = reports.read(at: time.shown) else { return leadBeat.stop() }
    // The paper is where the hand left it. Laying it out takes longer than a picture, and nobody sees that now.
    let isOver = leader.isLifted || CACurrentMediaTime() - leader.heardAt > Leader.patience
    if isOver, said == leader.shown, said == reports.newest { return layDown() }
    show(said, of: leader)
  }

  /// Goes the last bit of the way at once.
  private func showNewest() {
    guard let leader, let said = reports.newest else { return }
    show(said, of: leader)
  }

  private func show(_ said: HandReports.Said, of leader: Leader) {
    let isNew = said != leader.shown
    // Fingers that only touch the trackpad lead nowhere yet.
    guard isNew || lead != nil else { return }
    self.leader?.shown = said
    var anchor = leader.anchor
    anchor.seen = said.place
    // Whatever is held with the button meanwhile has to stay under the pointer, and for that the desk has to be laid out.
    if !isHeld || lead != nil { lead(said.size, keeping: anchor) } else { show(said.size, keeping: anchor) }
  }

  /// How the desk would lie at a size, and how it has to be seen to look like that as it lies now: the place under the
  /// hand stays under it, and everything is seen where it would lie, to the pixel. Nil if there is no such page.
  private func way(to zoom: CGFloat, keeping anchor: Anchor) -> Lead? {
    let next = makeLayout(zoom: zoom)
    guard let here = sheet(of: anchor.page), let there = next.index(of: anchor.page).map({ next.sheets[$0] }) else {
      return nil
    }
    let place = there.onDesk(anchor.point)
    let end = hold(
      CGPoint(x: anchor.staysAcross ? shown.origin.x : place.x - anchor.seen.x, y: place.y - anchor.seen.y), in: next,
      on: anchor.page)
    let larger = there.frame.width / here.frame.width
    let shift = CGVector(
      dx: there.frame.minX - larger * here.frame.minX - end.x + origin.x,
      dy: there.frame.minY - larger * here.frame.minY - end.y + origin.y)
    return Lead(next: next, end: end, larger: larger, shift: shift)
  }

  /// Shows the pages at another size without laying anything out. Called once for each picture of the screen while a hand
  /// leads, also while it rests.
  func lead(_ zoom: CGFloat, keeping anchor: Anchor) {
    // The hand has it. A way that the paper was still on ends where it is seen, or at its end if it was stopped before.
    if flight != nil { stopFlight(whateverItIs: true) }
    finishFlight()
    guard var way = way(to: zoom, keeping: anchor) else { return show(zoom, keeping: anchor) }
    let isElsewhere = lead.map { $0.larger != way.larger || $0.shift != way.shift || $0.end != way.end } ?? true
    way.covered = lead?.covered ?? visible.insetBy(dx: 0, dy: -visible.height * 0.5)
    lead = way
    // All that is seen at once is handed over at once.
    Glide.still {
      if isElsewhere {
        showLead()
        scrollView.showPlace(way.end, on: way.next)
        if lens != nil { showLens() }
      }
      // The notes beside the paper go along in the same picture.
      updatePlace()
    }
    // Pages that come into sight have their paper.
    let seen = seenOfDesk
    if seen.minY < way.covered.minY || seen.maxY > way.covered.maxY {
      lead?.covered = seen.insetBy(dx: 0, dy: -seen.height * 0.5)
      showVisible(isResting: false)
    }
    followPrint()
  }

  /// The pages and what is on them get larger. What has a measure of its own keeps it: the reach of a shadow, how wide a
  /// line is, and how large the dots are that a mark is held at.
  private func showLead() {
    let larger = lead?.larger ?? 1
    let shift = lead?.shift ?? .zero
    let seen = CATransform3DConcat(
      CATransform3DMakeScale(larger, larger, 1), CATransform3DMakeTranslation(shift.dx, shift.dy, 0))
    for layer in view.sheets { layer.transform = seen }
    for (id, layer) in pageLayers {
      guard let sheet = sheet(of: id) else { continue }
      place(layer, sheet)
      if let shadow = shadows[id] { placeShadow(shadow, of: sheet) }
    }
    overlay.keepMeasures(at: 1 / larger, in: seenOfDesk)
  }

  // MARK: Laying it out

  /// Lays the desk out as the hand means it, now that it has let go or that something else needs it. What the hand said
  /// last counts, also if no picture has shown it yet. Nothing that is seen moves by a pixel.
  func settleLead() {
    guard let leader, let said = reports.newest else { return }
    forgetHand()
    var anchor = leader.anchor
    anchor.seen = said.place
    // Something else came before the pages could go back to a size that they can have.
    let size = leader.isLifted ? CGFloat(ZoomScale.clamped(Double(said.size))) : said.size
    if size != said.size { rule = .fixed(size) }
    guard !isHeld || lead != nil else { return leader.shown == said ? () : show(size, keeping: anchor) }
    // Fingers that only touched the trackpad have led nowhere.
    guard lead != nil || said != leader.found, let way = way(to: size, keeping: anchor) else { return dropLead() }
    Glide.still {
      if way.next == layout, way.end == origin {
        dropLead()
        updatePlace()
      } else {
        lay(out: way.next, keeping: nil, at: way.end, moves: false)
      }
      showVisible()
      overlay.update(self)
      typing.place(blinksOn: true)
      followPointer()
      showLens()
      showPointer()
    }
  }

  /// The same when pages have come or gone. The desk is laid out with those that the hand led, so that they are seen
  /// making room for the others.
  func settleLeadAsItWas() {
    guard let lead else { return settleLead() }
    rule = .fixed(CGFloat(ZoomScale.clamped(Double(lead.next.zoom))))
    forgetHand()
    laysAsItWas = true
    lay(out: lead.next, keeping: nil, at: lead.end, moves: false)
    laysAsItWas = false
  }

  /// The paper is where the hand has left it, and rests there.
  private func layDown() {
    var anchor = leader?.anchor
    if let place = reports.newest?.place { anchor?.seen = place }
    leader?.isLifted = false
    settleLead()
    // Beyond the smallest and the largest size it goes back.
    let zoom = CGFloat(ZoomScale.clamped(Double(layout.zoom)))
    if zoom != layout.zoom { self.zoom(to: .fixed(zoom), keeping: anchor ?? self.anchor(at: middle), isGentle: true) }
    settleSoon()
  }

  /// Nothing leads any more.
  func forgetHand() {
    leadBeat.stop()
    handEnds?.cancel()
    leader = nil
    reports.forget()
  }

  /// The desk is seen as it is laid out, whatever a hand had led to.
  func dropLead() {
    guard lead != nil else { return }
    lead = nil
    Glide.still { showLead() }
  }
}
