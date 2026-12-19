import AppKit
import MarginCore
import MarginUI

/// Draws with the pen or the highlighter.
///
/// The line is shown in a layer of its own that is changed with every report from the pointer, so
/// it never waits for anything else. When the pointer rests, a rough circle, box, line or arrow
/// becomes a clean one.
@MainActor
final class InkGesture: PointerGesture {
  private unowned let desk: DeskController
  private let page: Page
  private let sheet: DeskLayout.Sheet
  private let options: DrawOptions
  private let start: DeskPoint
  private let layer = InkLayer()
  private var points: [CGPoint]
  private var ahead = InkForesight()
  private var rest: Timer?
  private var restedAt: CGPoint?
  private var clean: Mark?
  var scrollsAlong: Bool { false }

  /// How long the pointer has to be still.
  static let resting: TimeInterval = 0.45

  init(_ desk: DeskController, at start: DeskPoint, _ sheet: DeskLayout.Sheet) {
    self.desk = desk
    self.start = start
    self.sheet = sheet
    page = start.page
    options = desk.model.options.draw
    points = [start.point]
    ahead.add(start.point, at: start.time)
    layer.style(options, pixels: desk.pixels * sheet.scale.width)
    desk.pageLayers[page.id]?.live.addSublayer(layer)
    // Reports that came close together would otherwise be thrown away.
    NSEvent.isMouseCoalescingEnabled = false
  }

  func move(to point: DeskPoint) {
    let place = point.on(sheet, page).point
    if let clean { return bend(clean, to: place) }
    points.append(place)
    ahead.add(place, at: point.time)
    show()
    if restedAt.map({ hypot($0.x - place.x, $0.y - place.y) > point.near(2.5) }) ?? true {
      restedAt = place
      waitForRest()
    }
  }

  private func show() {
    let next = ahead.next.map { points + [$0] } ?? points
    layer.show(Stroke(smoothing: next).path, on: page.size)
  }

  // MARK: Resting

  private func waitForRest() {
    rest?.invalidate()
    let timer = Timer(timeInterval: Self.resting, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.becomeClean() }
    }
    RunLoop.main.add(timer, forMode: .common)
    rest = timer
  }

  private func becomeClean() {
    guard clean == nil, let shape = CleanShape(points) else { return }
    let mark = shape.mark(insteadOf: rough)
    if options.shape == .highlighter, case .line = mark.kind {
    } else if options.shape == .highlighter {
      return
    }
    clean = mark
    layer.morph(to: mark.linePath, on: page.size)
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
  }

  /// The end of a clean line or arrow still follows the pointer.
  private func bend(_ mark: Mark, to point: CGPoint) {
    var mark = mark
    switch mark.kind {
    case .line(let from, _): mark.kind = .line(from: from, to: point)
    case .arrow(let from, _): mark.kind = .arrow(from: from, to: point)
    default: return
    }
    if let restedAt, hypot(restedAt.x - point.x, restedAt.y - point.y) < start.near(4) { return }
    restedAt = nil
    clean = mark
    layer.show(mark.linePath, on: page.size)
  }

  // MARK: The end

  private var rough: Mark {
    options.shape == .highlighter
      ? Mark(
        .highlighter(Stroke(smoothing: points)), ink: options.colour.ink, width: options.lineWidth)
      : .pen(points, ink: options.colour.ink, width: options.lineWidth)
  }

  func end(at point: DeskPoint) {
    if clean == nil, point.distance(to: start) > 0 { points.append(point.on(sheet, page).point) }
    let mark = clean ?? rough
    stop()
    guard points.count > 1, isLarger(than: 3) else { return desk.click(at: start) }
    desk.model.add(mark, to: page.id)
  }

  private func isLarger(than distance: CGFloat) -> Bool {
    let limit = start.near(distance)
    return points.contains { hypot($0.x - points[0].x, $0.y - points[0].y) > limit }
  }

  func cancel() { stop() }

  private func stop() {
    rest?.invalidate()
    layer.removeFromSuperlayer()
    NSEvent.isMouseCoalescingEnabled = true
  }
}

/// Guesses where the pointer will be when the next picture is on the screen.
///
/// What is reported now is seen one or two frames later, and the line would trail behind the pointer
/// by as much. The guess is only ever drawn, and the next report replaces it.
struct InkForesight {
  private var recent: [(point: CGPoint, time: TimeInterval)] = []
  static let seconds: TimeInterval = 0.012
  static let farthest: CGFloat = 14

  mutating func add(_ point: CGPoint, at time: TimeInterval) {
    recent.append((point, time))
    if recent.count > 4 { recent.removeFirst() }
  }

  var next: CGPoint? {
    guard recent.count > 2, let first = recent.first, let last = recent.last else { return nil }
    let time = last.time - first.time
    // After a pause nothing is known about where it goes.
    guard time > 0.001, time < 0.12 else { return nil }
    let before = recent[recent.count - 2].point
    let newest = CGVector(dx: last.point.x - before.x, dy: last.point.y - before.y)
    let whole = CGVector(dx: last.point.x - first.point.x, dy: last.point.y - first.point.y)
    // Where it turns sharply, a guess would overshoot the corner.
    let along = newest.dx * whole.dx + newest.dy * whole.dy
    let lengths = hypot(newest.dx, newest.dy) * hypot(whole.dx, whole.dy)
    guard lengths > 0, along / lengths > 0.8 else { return nil }
    var step = CGVector(
      dx: whole.dx / time * Self.seconds, dy: whole.dy / time * Self.seconds)
    let length = hypot(step.dx, step.dy)
    if length > Self.farthest {
      step = CGVector(dx: step.dx * Self.farthest / length, dy: step.dy * Self.farthest / length)
    }
    return CGPoint(x: last.point.x + step.dx, y: last.point.y + step.dy)
  }
}

/// A line that is being drawn. It looks like the mark it will become.
final class InkLayer: CAShapeLayer {
  override init() {
    super.init()
    fillColor = nil
    lineCap = .round
    lineJoin = .round
    zPosition = 10_000
  }

  override init(layer: Any) { super.init(layer: layer) }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Layers are never read from a file.") }

  // Every change must be seen at once.
  override func action(forKey event: String) -> (any CAAction)? { nil }

  func style(_ options: DrawOptions, pixels: CGFloat) {
    strokeColor = options.colour.ink.colour
    lineWidth = options.lineWidth
    contentsScale = pixels
    if options.shape == .highlighter {
      opacity = 0.4
      lineCap = .butt
    }
    if options.shape == .box { lineJoin = .miter }
  }

  /// `path` is measured from the bottom left of the page.
  func show(_ path: CGPath, on page: CGSize) {
    var upright = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: page.height)
    removeAnimation(forKey: "morph")
    self.path = path.copy(using: &upright)
  }

  /// The rough line gives way to the clean one.
  func morph(to path: CGPath, on page: CGSize) {
    show(path, on: page)
    let fade = CATransition()
    fade.type = .fade
    fade.duration = 0.14
    add(fade, forKey: "morph")
  }
}

extension Mark {
  /// The line along the middle of a drawn mark, as it is drawn in the copy.
  var linePath: CGPath {
    let path = CGMutablePath()
    switch kind {
    case .pen(let stroke), .highlighter(let stroke): return stroke.path
    case .highlight(let words): return words.path
    case .line(let from, let to): path.addLines(between: [from, to])
    case .arrow(let from, let to):
      path.addLines(between: [from, to])
      for barb in arrowBarbs(from, to) { path.addLines(between: [to, barb]) }
    case .box(let rect): path.addRect(outline(in: rect))
    case .circle(let rect): path.addEllipse(in: outline(in: rect))
    case .text, .answer, .signature, .blackout: break
    }
    return path
  }
}
