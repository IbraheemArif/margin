import AppKit
import MarginCore
import MarginUI

/// How the desk was before it went close, to go back there.
struct CloseUp {
  let rule: ZoomRule
  let zoom: CGFloat
  /// How large the pages are while one place after another is written in.
  let near: CGFloat
}

// Going from one place on the pages to the next, close enough to see what is written there.
extension DeskController {
  /// Begins a flight over some places. All of them are seen at one size, because a size that changes each time makes
  /// people dizzy.
  public func beginCloseUp(of areas: [CGRect]) {
    guard closeUp == nil, !Glide.reducesMotion, !layout.sheets.isEmpty else { return }
    if isZooming { glider.finish() }
    let zoom = layout.zoom
    let widest = areas.map(\.width).max() ?? 200
    // There is paper to be seen round it, so that one knows where on the page that is.
    let fits = freeWidth * 0.8 / max(widest + 60, 1)
    closeUp = CloseUp(rule: rule, zoom: zoom, near: max(min(zoom * 2.5, fits, 5), zoom * 1.35))
  }

  /// The paper that isn't under the margin.
  private var freeWidth: CGFloat { max(viewport.width - Measure.margin, 100) }

  /// Flies to a place. On a long way it rises a little on the way there, so that one sees where it goes.
  public func fly(to id: Page.ID, _ area: CGRect, seconds: Double) {
    guard let closeUp else { return reveal(id, area.insetBy(dx: -30, dy: -60), isGentle: true) }
    fly(to: id, CGPoint(x: area.midX, y: area.midY), zoom: closeUp.near, seconds: seconds)
  }

  /// Goes back to the size from before. The last place stays in view.
  public func endCloseUp(isGentle: Bool) {
    guard let closeUp else { return }
    let end = { [weak self] in
      guard let self else { return }
      self.closeUp = nil
      self.rule = closeUp.rule
      self.showVisible()
    }
    glider.stop()
    guard let here = anchor(at: CGPoint(x: freeWidth / 2, y: viewport.height * 0.42)) else { return end() }
    guard isGentle else {
      setCamera(here.page, here.point, here.page, here.point, 1, zoom: closeUp.zoom)
      return end()
    }
    fly(to: here.page, here.point, zoom: closeUp.zoom, seconds: 0.7, then: end)
  }

  private func fly(
    to id: Page.ID, _ point: CGPoint, zoom target: CGFloat, seconds: Double, then done: @escaping () -> Void = {}
  ) {
    glider.stop()
    guard let here = anchor(at: CGPoint(x: freeWidth / 2, y: viewport.height * 0.42)), let from = sheet(of: here.page),
      let to = sheet(of: id)
    else { return done() }
    let (first, last) = (log2(layout.zoom), log2(target))
    let (a, b) = (from.onDesk(here.point), to.onDesk(point))
    let far = min(hypot(a.x - b.x, a.y - b.y) / max(viewport.height, 1), 2)
    let rise = min(far * 0.28, 0.42)
    let end: CGFloat = 1_000
    glider.go(
      .size, from: .zero, to: CGPoint(x: end, y: 0), seconds: seconds * (0.85 + 0.25 * Double(far)),
      on: view.window?.screen
    ) { [weak self] place in
      let part = min(max(place.x / end, 0), 1)
      let zoom = pow(2, first + (last - first) * part - rise * sin(.pi * part))
      self?.setCamera(here.page, here.point, id, point, part, zoom: zoom)
      if place.x == end { done() }
    }
  }

  /// Shows the place between two others, at a size.
  private func setCamera(
    _ from: Page.ID, _ start: CGPoint, _ to: Page.ID, _ end: CGPoint, _ part: CGFloat, zoom: CGFloat
  ) {
    let next = makeLayout(zoom: zoom)
    guard let first = next.index(of: from), let last = next.index(of: to) else { return }
    let (a, b) = (next.sheets[first].onDesk(start), next.sheets[last].onDesk(end))
    let middle = CGPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
    let sheet = next.sheets[part < 0.5 ? first : last]
    show(
      zoom,
      keeping: Anchor(
        page: sheet.id, point: sheet.onPage(middle), seen: CGPoint(x: freeWidth / 2, y: viewport.height * 0.42)))
  }
}
