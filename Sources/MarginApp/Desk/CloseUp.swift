import AppKit
import MarginCore
import MarginUI

/// How the desk is seen while somebody watches things being written on it.
///
/// Nothing is laid out again on the way: the sheets lie where they lay, and only the view of them moves. That is a
/// picture that the Mac moves by itself, so it stays smooth whatever else there is to do.
struct CloseUp {
  /// What lies in the middle of the window, on the desk, and how much larger it is than it was.
  struct View: Equatable {
    var middle: CGPoint
    var scale: CGFloat
  }

  var view: View
  /// How much larger the pages are while one place after another is written in. It is the same for all of them, because
  /// a size that changes each time makes people dizzy.
  let near: CGFloat
  /// Where something is still to be written, with the page it is on.
  var places: [(page: Page.ID, area: CGRect)]
  /// They have to stay on the desk, also where nobody would see them.
  var pages: Set<Page.ID> = []
  var isReturning = false
}

// Going from one place on the pages to the next, close enough to see what is written there.
extension DeskController {
  /// How much larger the pages are seen than they are laid out.
  var magnified: CGFloat { closeUp?.near ?? 1 }

  public func beginCloseUp(of places: [(page: Page.ID, area: CGRect)]) {
    guard closeUp == nil, !Glide.reducesMotion, !layout.sheets.isEmpty else { return }
    // A walk from blank to blank has ended, and the paper is back at once.
    settleLead()
    finishFlight()
    glider.finish()
    let zoom = layout.zoom
    let widest = places.map(\.area.width).max() ?? 200
    // There is paper to be seen round it, so that one knows where on the page that is.
    let fits = viewport.width * 0.7 / max(widest + 60, 1)
    let near = max(min(zoom * 2.4, fits, 4.5), zoom * 1.35) / zoom
    closeUp = CloseUp(view: CloseUp.View(middle: middleOfView, scale: 1), near: near, places: places)
    margin.isLevel = false
    onCloseUp(true)
    prepareCloseUp()
  }

  private var middleOfView: CGPoint { CGPoint(x: visible.midX, y: visible.midY) }

  /// Flies to a place, and returns how long that takes.
  @discardableResult
  public func fly(to id: Page.ID, _ area: CGRect, pace: Double) -> Double {
    guard let closeUp, let sheet = sheet(of: id) else {
      reveal(id, area.insetBy(dx: -30, dy: -60), isGentle: true)
      return Glide.reducesMotion ? 0 : 0.4 * pace
    }
    self.closeUp?.pages = Set([id]).union(closeUp.pages.filter { pageLayers[$0] != nil }.suffix(1))
    showVisible()
    prepareCloseUp()
    return fly(to: view(of: area, on: sheet, closeUp.near), pace: pace)
  }

  /// Goes back to how it was before. If the last place couldn't be seen there, it is gone to.
  public func endCloseUp(isGentle: Bool) {
    guard let closeUp else { return }
    // It has begun already, and can only be over sooner.
    if closeUp.isReturning { return isGentle ? () : finishCloseUp() }
    if let last = closeUp.places.last, let sheet = sheet(of: last.page) {
      let place = sheet.onDesk(CGPoint(x: last.area.midX, y: last.area.midY))
      if !visible.insetBy(dx: 0, dy: 60).contains(CGPoint(x: visible.midX, y: place.y)) {
        // The paper goes there at once, and what is seen of it stays as it is.
        scroll(to: CGPoint(x: origin.x, y: place.y - viewport.height * 0.42))
        show(closeUp.view)
      }
    }
    guard isGentle else { return finishCloseUp() }
    // The margin says what is left before anybody sees it again.
    self.closeUp?.isReturning = true
    updateMargin()
    onCloseUp(false)
    let seconds = fly(to: CloseUp.View(middle: middleOfView, scale: 1), pace: 1)
    ending = Task { [weak self] in
      try? await Task.sleep(for: .seconds(seconds))
      if !Task.isCancelled { self?.finishCloseUp() }
    }
  }

  private func finishCloseUp() {
    ending?.cancel()
    ending = nil
    guard closeUp != nil else { return }
    closeUp = nil
    Glide.still {
      for layer in view.paper {
        layer.removeAnimation(forKey: "flight")
        layer.transform = CATransform3DIdentity
      }
      for layer in pageLayers.values { layer.endCloseUp() }
    }
    margin.isLevel = true
    onCloseUp(false)
    showVisible()
    updateMargin()
  }

  // MARK: The way there

  /// A place in the middle of the window. Where the page ends, the window ends as well, so that there is paper
  /// everywhere if there can be.
  private func view(of area: CGRect, on sheet: DeskLayout.Sheet, _ scale: CGFloat) -> CloseUp.View {
    var middle = sheet.onDesk(CGPoint(x: area.midX, y: area.midY))
    let (width, height) = (viewport.width / scale, viewport.height / scale)
    let room: CGFloat = 16
    let (left, right) = (sheet.frame.minX - room + width / 2, sheet.frame.maxX + room - width / 2)
    middle.x = left < right ? min(max(middle.x, left), right) : sheet.frame.midX
    let (top, foot) = (sheet.frame.minY - room + height / 2, sheet.frame.maxY + room - height / 2)
    // A little over the middle, where people look.
    middle.y = top < foot ? min(max(middle.y + height * 0.06, top), foot) : sheet.frame.midY
    return CloseUp.View(middle: middle, scale: scale)
  }

  private func transform(_ seen: CloseUp.View) -> CATransform3D {
    let middle = middleOfView
    return CATransform3DConcat(
      CATransform3DMakeScale(seen.scale, seen.scale, 1),
      CATransform3DMakeTranslation(
        middle.x - seen.middle.x * seen.scale, middle.y - seen.middle.y * seen.scale, 0))
  }

  private func show(_ seen: CloseUp.View) {
    closeUp?.view = seen
    Glide.still { for layer in view.paper { layer.transform = transform(seen) } }
  }

  private func fly(to end: CloseUp.View, pace: Double) -> Double {
    guard let start = closeUp?.view, start != end else { return 0 }
    let way = CloseUpPath(from: start, to: end, width: viewport.width)
    let seconds = min(max(way.length * 0.5, 0.5), 1.4) * pace
    let steps = max(Int(seconds * 60), 2)
    let flight = CAKeyframeAnimation(keyPath: "transform")
    flight.values = (0...steps).map { step in
      let part = Double(step) / Double(steps)
      // Begins and lands softly.
      let eased = part * part * part * (part * (part * 6 - 15) + 10)
      return NSValue(caTransform3D: transform(way.view(at: eased)))
    }
    flight.duration = seconds
    flight.calculationMode = .linear
    if let screen = view.window?.screen, screen.maximumFramesPerSecond > 60 {
      let most = Float(screen.maximumFramesPerSecond)
      flight.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: most, preferred: most)
    }
    show(end)
    for layer in view.paper { layer.add(flight, forKey: "flight") }
    return seconds
  }

  // MARK: Sharp pictures

  /// Draws what will be seen at the next few places before anybody is there.
  private func prepareCloseUp() {
    guard let closeUp else { return }
    let next = closeUp.places.prefix(4)
    for id in Set(next.map(\.page)) {
      guard let sheet = sheet(of: id), let layer = pageLayers[id] else { continue }
      let parts = next.filter { $0.page == id }.map { place -> CGRect in
        let seen = view(of: place.area, on: sheet, closeUp.near)
        let size = CGSize(width: viewport.width / seen.scale, height: viewport.height / seen.scale)
        return part(
          of: sheet,
          in: CGRect(
            x: seen.middle.x - size.width / 2, y: seen.middle.y - size.height / 2, width: size.width,
            height: size.height))
      }
      layer.prepareCloseUp(of: parts, pixels: pixels * sheet.scale.width * closeUp.near)
    }
  }

  /// Something was written, and the next place is another one.
  public func closeUpWrote() {
    if closeUp?.places.count ?? 0 > 1 { closeUp?.places.removeFirst() }
  }
}

/// The way from one view to another that looks the shortest: it rises a little on a long way, so that one sees where it
/// goes. See J. J. van Wijk and W. A. A. Nuij, *Smooth and efficient zooming and panning* (2003).
struct CloseUpPath {
  let length: Double
  private let place: (Double) -> CloseUp.View

  /// - Parameter width: Of the window.
  init(from start: CloseUp.View, to end: CloseUp.View, width: Double) {
    let bend = 1.1
    let (wide, close) = (width / start.scale, width / end.scale)
    let way = CGPoint(x: end.middle.x - start.middle.x, y: end.middle.y - start.middle.y)
    let distance = hypot(way.x, way.y)
    func between(_ part: Double, _ seen: Double) -> CloseUp.View {
      CloseUp.View(
        middle: CGPoint(x: start.middle.x + way.x * part, y: start.middle.y + way.y * part), scale: width / seen)
    }
    guard distance > 0.5 else {
      let rate = log(close / wide) / bend
      length = abs(rate)
      place = { part in part >= 1 ? end : between(part, wide * exp(bend * rate * part)) }
      return
    }
    let square = bend * bend
    let first = (close * close - wide * wide + square * square * distance * distance) / (2 * wide * square * distance)
    let last = (close * close - wide * wide - square * square * distance * distance) / (2 * close * square * distance)
    let (from, to) = (log(-first + sqrt(first * first + 1)), log(-last + sqrt(last * last + 1)))
    let length = (to - from) / bend
    self.length = length
    place = { part in
      guard part < 1 else { return end }
      let here = bend * length * part + from
      let gone = wide / square * (cosh(from) * tanh(here) - sinh(from))
      return between(min(max(gone / distance, 0), 1), wide * cosh(from) / cosh(here))
    }
  }

  /// - Parameter part: How much of the way is behind, from 0 to 1.
  func view(at part: Double) -> CloseUp.View { place(part) }
}
