import AppKit
import MarginCore
import MarginUI
import QuartzCore

/// A hand leads the size of the pages: two fingers on the trackpad, fingers with Command, or the number in the bar being
/// dragged. The desk stays laid out as it was. What is seen is that layout under one transform, which is all a report of
/// the hand changes, and the desk is laid out once, as `next`, when the hand rests or lets go.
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

  /// Shows the pages at another size without laying anything out: the place under the hand stays under it, and
  /// everything is seen where it would lie at that size, to the pixel.
  func lead(_ zoom: CGFloat, keeping anchor: Anchor) {
    // The hand has it. A way that the paper was still on ends where it is seen.
    if flight != nil { stopFlight(whateverItIs: true) }
    let next = makeLayout(zoom: zoom)
    guard let here = sheet(of: anchor.page), let there = next.index(of: anchor.page).map({ next.sheets[$0] }) else {
      return show(zoom, keeping: anchor)
    }
    let place = there.onDesk(anchor.point)
    let end = hold(
      CGPoint(x: anchor.staysAcross ? shown.origin.x : place.x - anchor.seen.x, y: place.y - anchor.seen.y), in: next,
      on: anchor.page)
    // Where a place of the desk as it lies is seen, if it is to look like the desk as it will lie.
    let larger = there.frame.width / here.frame.width
    let shift = CGVector(
      dx: there.frame.minX - larger * here.frame.minX - end.x + origin.x,
      dy: there.frame.minY - larger * here.frame.minY - end.y + origin.y)
    if lead == nil { holdMargin() }
    let covered = lead?.covered ?? visible.insetBy(dx: 0, dy: -visible.height * 0.5)
    lead = Lead(next: next, end: end, larger: larger, shift: shift, covered: covered)
    Glide.still {
      let seen = CATransform3DConcat(
        CATransform3DMakeScale(larger, larger, 1), CATransform3DMakeTranslation(shift.dx, shift.dy, 0))
      for layer in view.paper { layer.transform = seen }
    }
    updatePlace()
    // Pages that come into sight have their paper. Sharp pictures wait until the hand does.
    let seen = seenOfDesk
    if seen.minY < covered.minY || seen.maxY > covered.maxY {
      lead?.covered = seen.insetBy(dx: 0, dy: -seen.height * 0.5)
      showVisible(isResting: false)
    }
    if lens != nil { showLens() }
    restSoon()
  }

  /// Lays the desk out as it is seen, once the hand rests or lets go. Nothing moves by a pixel.
  func settleLead() {
    guard let lead else { return }
    handRests?.cancel()
    self.lead = nil
    Glide.still {
      for layer in view.paper { layer.transform = CATransform3DIdentity }
      lay(out: lead.next, keeping: nil, at: lead.end, moves: false)
    }
    releaseMargin()
    showVisible()
    overlay.update(self)
    typing.place()
    followPointer()
    showLens()
    showPointer()
  }

  /// Something else lays the desk out. What the hand led to is over.
  func dropLead() {
    guard lead != nil else { return }
    handRests?.cancel()
    lead = nil
    releaseMargin()
    Glide.still { for layer in view.paper { layer.transform = CATransform3DIdentity } }
  }

  /// The hand has rested for a moment: sharp pictures are asked for at the size that is seen, and a little later the
  /// desk is laid out. They are the same pictures then, so nothing is drawn twice.
  private func restSoon() {
    handRests?.cancel()
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self, self.lead != nil else { return }
        self.showVisible()
        let settle = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.settleLead() } }
        self.handRests = settle
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(60), execute: settle)
      }
    }
    handRests = work
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(30), execute: work)
  }
}
