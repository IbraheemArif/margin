import AppKit
import MarginCore
import MarginUI
import QuartzCore

/// How far what is seen still is from where the desk is laid out. All of it is nothing once the paper has landed.
struct Behind: Equatable {
  /// How much larger the paper is seen than it is laid out, less one.
  var scale: CGFloat = 0
  /// Where the top left of the desk is seen, on the desk as it is laid out.
  var shift = CGVector.zero
  /// The same for the notes of the margin, which lie over the desk and aren't moved with it: how far they are scrolled.
  var scroll: CGFloat = 0

  fileprivate var numbers: [CGFloat] {
    get { [scale, shift.dx, shift.dy, scroll] }
    set { (scale, shift, scroll) = (newValue[0], CGVector(dx: newValue[1], dy: newValue[2]), newValue[3]) }
  }

  /// Nobody could see that it isn't there yet.
  var isNothing: Bool {
    abs(scale) < 0.0003 && numbers.dropFirst().allSatisfy { abs($0) < 0.3 }
  }
}

/// The paper on its way to where it is laid out already.
///
/// The desk is laid out once, at the goal, so the caret, a click and an input method are right from the first moment.
/// What is seen comes from where it was: the layers that everything lies in are moved by the Mac's window server, which
/// goes on whatever the app does meanwhile. Each number follows a spring without a bounce, so a new goal goes on from
/// the place and the speed there are.
struct Flight {
  /// How long coming close to a blank takes, as the design counts the time of a spring.
  static let seconds = 0.34
  /// How many times as long every way takes. A test that looks at something while the paper is on its way takes longer
  /// ones: on a busy Mac a press alone can last as long as a way does.
  @MainActor static var times = 1.0
  /// How quick this one is: another size from the bar or a wheel takes less time than a way across the page.
  private let stiffness: CGFloat

  let from: Behind
  /// How fast each of them changed when it began, in a second.
  let pace: Behind
  let start: CFTimeInterval
  /// How long it takes until nobody could see that it isn't there yet.
  let duration: Double
  /// Everything that is seen on the way, on the desk as it is laid out.
  let reach: CGRect
  /// It was stopped, and only comes to where the paper can lie. Nothing stops it a second time.
  let settles: Bool
  /// It leads to a size that somebody chose. A scroll or a press on the way leaves that size alone.
  var keepsSize = false
  /// It is a step to another size. The notes of the margin stay level with what they are about all the way.
  var isStep = false

  init(
    from: Behind, pace: Behind, start: CFTimeInterval, reach: CGRect, settles: Bool = false,
    seconds: Double = Flight.seconds
  ) {
    (self.from, self.pace, self.start, self.reach, self.settles) = (from, pace, start, reach, settles)
    stiffness = 2 * CGFloat.pi / seconds
    var time = 0.05
    while time < 1.5 * max(seconds / Self.seconds, 1), !Self.behind(from, pace, after: time, stiffness).isNothing {
      time += 1.0 / 60
    }
    duration = time
  }

  func behind(at time: CFTimeInterval) -> Behind {
    time - start >= duration ? Behind() : Self.behind(from, pace, after: max(time - start, 0), stiffness)
  }

  func pace(at time: CFTimeInterval) -> Behind {
    guard time - start < duration else { return Behind() }
    let after = CGFloat(max(time - start, 0))
    var now = Behind()
    now.numbers = zip(from.numbers, pace.numbers).map { start, first in
      let push = first + stiffness * start
      return (push - stiffness * (start + push * after)) * exp(-stiffness * after)
    }
    return now
  }

  /// A spring with just enough damping not to bounce.
  private static func behind(_ from: Behind, _ pace: Behind, after time: Double, _ stiffness: CGFloat) -> Behind {
    let after = CGFloat(time)
    var now = Behind()
    now.numbers = zip(from.numbers, pace.numbers).map { start, first in
      (start + (first + stiffness * start) * after) * exp(-stiffness * after)
    }
    return now
  }

  /// What the window server shows of it, a picture for each 120th of a second.
  func pictures() -> (values: [NSValue], seconds: Double) {
    let steps = max(Int((duration * 120).rounded(.up)), 2)
    let values = (0...steps).map { step in
      NSValue(
        caTransform3D: Self.transform(
          step == steps ? Behind() : Self.behind(from, pace, after: Double(step) / 120, stiffness)))
    }
    return (values, Double(steps) / 120)
  }

  static func transform(_ behind: Behind) -> CATransform3D {
    CATransform3DConcat(
      CATransform3DMakeScale(1 + behind.scale, 1 + behind.scale, 1),
      CATransform3DMakeTranslation(behind.shift.dx, behind.shift.dy, 0))
  }
}

/// Between two pictures of the screen, on the clock that events are stamped with.
struct FrameTime {
  /// When the screen showed the one before. It goes on evenly, also if this is heard of late.
  let shown: CFTimeInterval
  /// When the one that is made now has to be ready.
  let due: CFTimeInterval
}

/// Is told by the screen each time it is about to show another picture, and by a timer if there is no screen.
@MainActor
final class FrameBeat {
  private var timer: Timer?
  private var link: CADisplayLink?
  /// When the screen said something last.
  private var heardAt = CACurrentMediaTime()
  private var work: (FrameTime) -> Void = { _ in }

  var isGoing: Bool { timer != nil }

  func go(on screen: NSScreen?, _ work: @escaping (FrameTime) -> Void) {
    self.work = work
    guard timer == nil else { return }
    heardAt = CACurrentMediaTime()
    let link = screen?.displayLink(target: Tick { [weak self] in self?.beat($0) }, selector: #selector(Tick.fire(_:)))
    if let screen, screen.maximumFramesPerSecond > 60 {
      let most = Float(screen.maximumFramesPerSecond)
      link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: most, preferred: most)
    }
    link?.add(to: .main, forMode: .common)
    self.link = link
    // A screen that is off or asleep has no beat, and the way has to end all the same.
    let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        let now = CACurrentMediaTime()
        guard let self, self.isGoing, self.link == nil || now - self.heardAt > 0.05 else { return }
        self.work(FrameTime(shown: now, due: now + 1.0 / 120))
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    link?.invalidate()
    link = nil
  }

  private func beat(_ link: CADisplayLink) {
    guard isGoing else { return }
    let now = CACurrentMediaTime()
    heardAt = now
    // Heard of late, because the app was busy, it speaks of a picture that has gone by. The next one is meant.
    let length = max(link.targetTimestamp - link.timestamp, 1.0 / 480)
    let missed = max(((now - link.timestamp) / length).rounded(.down), 0) * length
    work(FrameTime(shown: link.timestamp + missed, due: link.targetTimestamp + missed))
  }
}

private final class Tick: NSObject {
  private let work: @MainActor (CADisplayLink) -> Void

  init(_ work: @escaping @MainActor (CADisplayLink) -> Void) { self.work = work }

  @MainActor @objc func fire(_ link: CADisplayLink) { work(link) }
}

// Laying the desk out somewhere else, and letting it be seen coming from where it was.
extension DeskController {
  private static let flightKey = "camera"
  /// Further than this many windows the paper doesn't fly. It begins a little before its goal and fades in.
  private static let farthest: CGFloat = 1.5
  private static let shortWay: CGFloat = 160
  private static let fadeIn = 0.14

  /// How far what is seen is from where things are laid out, at this moment, or in the picture that is being made.
  var behind: Behind {
    flight?.behind(at: flightSeenAt ?? max(CACurrentMediaTime(), flightToldAt)) ?? Behind()
  }

  /// Lays the desk out as it will be, and shows it coming from where it is seen now.
  ///
  /// - Parameters:
  ///   - point: Where the desk is scrolled to then. It is held to where it can be scrolled.
  ///   - page: A page near what is looked at. What is seen of it stays where it is at the first moment.
  ///   - level: A height on that page, from its foot. The note beside it stays beside it on the way.
  ///   - seen: Where things are seen now, if that isn't said by a flight any more.
  ///   - keepsSize: Somebody chose that size, and it stays whatever stops the paper on the way.
  func glide(
    to next: DeskLayout, at point: CGPoint, around page: Page.ID, level: CGFloat? = nil, seen: (Behind, Behind)? = nil,
    keepsSize: Bool = false, step: Bool = false, seconds: Double = Flight.seconds
  ) {
    let seconds = seconds * Flight.times
    // What a hand led to is laid out first, and the way begins from there.
    settleLead()
    let wasStep = flight?.isStep == true
    let time = CACurrentMediaTime()
    let (old, before) = (layout, origin)
    var (was, pace) = seen ?? (flight?.behind(at: time) ?? Behind(), flight?.pace(at: time) ?? Behind())
    let end = hold(point, in: next, on: page)
    guard let a = old.index(of: page).map({ old.sheets[$0] }), let b = next.index(of: page).map({ next.sheets[$0] })
    else {
      endFlight()
      settle(in: next, at: end)
      return arrive()
    }
    // Where a place of the desk as it will be lies on the desk as it was.
    let larger = a.frame.width / b.frame.width
    let moved = CGVector(dx: a.frame.minX - larger * b.frame.minX, dy: a.frame.minY - larger * b.frame.minY)
    let seenLarger = 1 + was.scale
    var from = Behind()
    from.scale = seenLarger * larger - 1
    from.shift = CGVector(
      dx: seenLarger * moved.dx + was.shift.dx - before.x + end.x,
      dy: seenLarger * moved.dy + was.shift.dy - before.y + end.y)
    var first = Behind()
    first.scale = pace.scale * larger
    first.shift = CGVector(dx: pace.scale * moved.dx + pace.shift.dx, dy: pace.scale * moved.dy + pace.shift.dy)
    // The notes stay level with what they are about: beside this height at the first moment, as at the last.
    let height = level ?? b.size.height / 2
    let levels = (
      a.onDesk(CGPoint(x: 0, y: height)).y - old.paperTop, b.onDesk(CGPoint(x: 0, y: height)).y - next.paperTop
    )
    if wasStep {
      // On the way of a step they went along with the size as well. What that is beside this height is a scroll.
      let y = a.onDesk(CGPoint(x: 0, y: height)).y
      (was.scroll, pace.scroll) = (-was.scale * y - was.shift.dy, -pace.scale * y - pace.shift.dy)
    }
    from.scroll = before.y - old.paperTop + was.scroll + levels.1 - levels.0 - (end.y - next.paperTop)
    first.scroll = pace.scroll
    // The margin and the messages are views beside the paper. They come from where they were as well, moved by the
    // window server like the paper, so that they never wait for the app.
    let beside = (
      margin: marginLeft(in: old, scrolled: before.x) - marginLeft(in: next, scrolled: end.x),
      middle: old.paperMiddle(scrolled: before.x) - next.paperMiddle(scrolled: end.x)
    )

    endFlight()
    guard !from.isNothing || !first.isNothing else {
      settle(in: next, at: end)
      return arrive()
    }
    guard !Glide.reducesMotion else {
      // No movement: it is there at once, and fades in.
      settle(in: next, at: end)
      for layer in view.paper { Glide.fadeIn(layer) }
      return arrive()
    }
    // Where the middle of what will be seen is seen now. Past too many pages nobody can follow.
    let room = CGSize(width: max(old.viewport.width, next.viewport.width), height: next.viewport.height)
    let middle = CGPoint(x: end.x + room.width / 2, y: end.y + room.height / 2)
    let away = CGVector(dx: from.scale * middle.x + from.shift.dx, dy: from.scale * middle.y + from.shift.dy)
    var isFar = false
    if abs(away.dx) > room.width * Self.farthest || abs(away.dy) > room.height * Self.farthest {
      let length = max(hypot(away.dx, away.dy), 1)
      let short = CGVector(dx: away.dx / length * Self.shortWay, dy: away.dy / length * Self.shortWay)
      (from, first, isFar) = (Behind(shift: short, scroll: -short.dy), Behind(), true)
    }
    let larger0 = 1 + from.scale
    let reach = CGRect(
      x: (end.x - from.shift.dx) / larger0, y: (end.y - from.shift.dy) / larger0, width: room.width / larger0,
      height: room.height / larger0
    ).union(CGRect(origin: end, size: room)).insetBy(dx: -40, dy: -40)
    flight = Flight(from: from, pace: first, start: time, reach: reach, settles: seen != nil, seconds: seconds)
    flight?.isStep = step
    settle(in: next, at: end)
    showVisible()
    overlay.update(self)
    typing.place()
    showLens()
    // From rest it begins once everything is in its place, so the work before it is never seen as a jump. What was
    // moving goes on from the moment it was looked at.
    if was == Behind(), pace == Behind() {
      flight = Flight(
        from: from, pace: first, start: CACurrentMediaTime(), reach: reach, settles: seen != nil, seconds: seconds)
    }
    flight?.keepsSize = keepsSize
    flight?.isStep = step
    showFlight(fadesIn: isFar)
    onFlight(beside.margin, beside.middle, seconds)
    flightBeat.go(on: view.window?.screen) { [weak self] in self?.flightBeats($0) }
  }

  /// Puts the desk where it will be. Between two blanks the pages lie as they did, and only the place is another.
  private func settle(in next: DeskLayout, at end: CGPoint) {
    if next == layout { scroll(to: end) } else { lay(out: next, keeping: nil, at: end, moves: false) }
  }

  /// Where the margin begins in a layout, from the left of what is seen.
  func marginLeft(in layout: DeskLayout, scrolled x: CGFloat) -> CGFloat {
    layout.aside > 0 ? scrollView.bounds.width - layout.aside : layout.marginLeft(scrolled: x)
  }

  /// The nearest place that the desk can be scrolled to in a layout, with a page in view if one is shown at a time.
  func hold(_ point: CGPoint, in next: DeskLayout, on page: Page.ID) -> CGPoint {
    var point = CGPoint(
      x: min(max(point.x, 0), max(next.size.width - next.viewport.width, 0)),
      y: min(max(point.y, 0), max(next.size.height - next.viewport.height, 0)))
    if let index = next.index(of: page) { point.y = next.held(point.y, on: index) }
    return CGPoint(x: (point.x * pixels).rounded() / pixels, y: (point.y * pixels).rounded() / pixels)
  }

  private func showFlight(fadesIn: Bool) {
    guard let flight else { return }
    let (values, seconds) = flight.pictures()
    let way = CAKeyframeAnimation(keyPath: "transform")
    way.values = values
    way.duration = seconds
    way.calculationMode = .linear
    if let screen = view.window?.screen, screen.maximumFramesPerSecond > 60 {
      let most = Float(screen.maximumFramesPerSecond)
      way.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: most, preferred: most)
    }
    for layer in view.paper {
      // It began when the desk was laid out, and not when the window server hears of it.
      way.beginTime = layer.convertTime(flight.start, from: nil)
      layer.add(way, forKey: Self.flightKey)
      if fadesIn { Glide.fadeIn(layer, seconds: Self.fadeIn) }
    }
  }

  private func flightBeats(_ time: FrameTime) {
    guard let flight else { return flightBeat.stop() }
    if CACurrentMediaTime() - flight.start >= flight.duration { return land() }
    // The window server has the paper further on by the time that this picture is seen, and what goes along is put there.
    (flightSeenAt, flightToldAt) = (time.due, time.due)
    defer { flightSeenAt = nil }
    updatePlace()
    if lens != nil { showLens() }
  }

  /// Takes the flight away and leaves everything where it is laid out.
  private func endFlight() {
    flightBeat.stop()
    guard flight != nil else { return }
    flight = nil
    for layer in view.paper { layer.removeAnimation(forKey: Self.flightKey) }
  }

  /// The paper is where it is laid out. What was only kept for the way goes, and what is seen is drawn sharp.
  private func land() {
    endFlight()
    updatePlace()
    showVisible()
    showPointer()
    if lens != nil { showLens() }
  }

  /// It is there without a way.
  private func arrive() {
    land()
    overlay.update(self)
    typing.place()
  }

  /// Is there at once, because something else is about to move the paper.
  func finishFlight() {
    if flight != nil { land() }
  }

  /// Stops the paper where it is seen, without a jump: the desk is laid out as it is seen now. What can't lie like
  /// that, such as paper at the side of a window that it doesn't fill, comes to where it can lie.
  ///
  /// - Parameter whateverItIs: Also on the way to a size that somebody chose, because fingers take the size over.
  func stopFlight(whateverItIs: Bool = false) {
    guard let flight, !flight.settles, whateverItIs || !flight.keepsSize else { return }
    let time = CACurrentMediaTime()
    let seen = flight.behind(at: time)
    guard !seen.isNothing else { return land() }
    let larger = 1 + seen.scale
    let zoom = CGFloat(ZoomScale.clamped(Double(layout.zoom * larger)))
    // The middle of what is seen stays in the middle.
    let middle = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
    let onDesk = CGPoint(
      x: (middle.x + origin.x - seen.shift.dx) / larger, y: (middle.y + origin.y - seen.shift.dy) / larger)
    guard let index = layout.nearestPage(to: onDesk) else { return land() }
    let sheet = layout.sheets[index]
    let onPage = sheet.onPage(onDesk)
    if abs(zoom - layout.zoom) > 0.0005 { rule = .fixed(zoom) }
    let next = makeLayout(zoom: abs(zoom - layout.zoom) > 0.0005 ? zoom : layout.zoom)
    guard let there = next.index(of: sheet.id).map({ next.sheets[$0].onDesk(onPage) }) else { return land() }
    glide(
      to: next, at: CGPoint(x: there.x - middle.x, y: there.y - middle.y), around: sheet.id, level: onPage.y,
      seen: (seen, Behind()))
  }
}

extension Behind {
  fileprivate init(shift: CGVector, scroll: CGFloat) {
    self.init()
    (self.shift, self.scroll) = (shift, scroll)
  }
}
