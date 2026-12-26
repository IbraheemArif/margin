import AppKit
import MarginCore
import MarginUI

/// Draws with the pen or the highlighter. A click leaves a dot.
///
/// The line is shown in a layer of its own that is changed with every report from the pointer, so
/// it never waits for anything else. While the pointer rests, a rough circle, box, line or arrow is
/// shown as a clean one. That is taken back if the hand goes on.
@MainActor
final class InkGesture: PointerGesture {
  private unowned let desk: DeskController
  private let page: Page
  private let options: DrawOptions
  private let layer = InkLayer()
  private var points: [CGPoint]
  private var ahead = InkForesight()
  private var rest: Timer?
  private var restedAt: CGPoint
  /// What the drawing was tidied to, and is still if the button is let go now.
  private var clean: Mark?
  var isClean: Bool { clean != nil }
  var scrollsAlong: Bool { false }

  /// How long the pointer has to be still.
  static let resting: TimeInterval = 0.45

  init(_ desk: DeskController, at start: DeskPoint) {
    self.desk = desk
    page = start.page
    options = desk.model.inHand.draw
    let first = start.point.kept(on: page.size, inset: options.lineWidth / 2)
    restedAt = first
    points = [first]
    ahead.add(first, at: start.time)
    layer.style(options, pixels: desk.pixels * start.scale)
    if options.shape == .highlighter { layer.liesLikeInk() }
    desk.pageLayers[page.id]?.live.addSublayer(layer)
    // Reports that came close together would otherwise be thrown away.
    NSEvent.isMouseCoalescingEnabled = false
    show()
  }

  func move(to point: DeskPoint) {
    // All of it stays on the paper.
    let place = point.on(page).kept(on: page.size, inset: options.lineWidth / 2)
    points.append(place)
    ahead.add(place, at: point.time)
    // A hand that rests still shakes a little, and more so on its way to letting go.
    let slip = point.near(clean == nil ? 2.5 : 6)
    if hypot(restedAt.x - place.x, restedAt.y - place.y) > slip {
      restedAt = place
      clean = nil
      waitForRest()
    }
    if clean == nil { show() }
  }

  private func show() {
    let next = ahead.next.map { points + [$0] } ?? points
    layer.show(Self.stroke(next).path, on: page.size)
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
    guard let shape = CleanShape(points) else { return }
    var mark = shape.mark(insteadOf: rough)
    if options.shape == .highlighter {
      // It stays see-through, and only becomes straight.
      guard case .line(let from, let to) = shape else { return }
      mark.kind = .highlighter(Stroke([from, to]))
    }
    clean = mark
    layer.morph(to: mark.linePath, on: page.size)
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
  }

  // MARK: The end

  private lazy var id = UUID()

  private var rough: Mark {
    let stroke = Self.stroke(points)
    return Mark(
      options.shape == .highlighter ? .highlighter(stroke) : .pen(stroke), ink: options.ink,
      width: options.lineWidth, id: id)
  }

  /// A line without any length is a dot.
  private static func stroke(_ points: [CGPoint]) -> Stroke {
    let stroke = Stroke(smoothing: points)
    guard let dot = stroke.points.first,
      stroke.points.allSatisfy({ hypot($0.x - dot.x, $0.y - dot.y) < 0.2 })
    else { return stroke }
    return Stroke([dot, CGPoint(x: dot.x + 0.2, y: dot.y)])
  }

  func end() {
    stop()
    desk.model.add(rough, to: page.id)
    // A step of its own, so that Undo gives back what was drawn.
    if let clean { desk.model.tidy(clean) }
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
    strokeColor = options.ink.colour
    lineWidth = options.lineWidth
    contentsScale = pixels
    if options.shape == .highlighter {
      opacity = 0.4
      lineCap = .butt
    }
    if options.shape == .box { lineJoin = .miter }
  }

  /// Dashes and what it is filled with, which a line by hand has none of.
  func style(like mark: Mark) {
    lineDashPattern = mark.dashes.map { $0.map { NSNumber(value: Double($0)) } }
    if lineDashPattern != nil { lineCap = .butt }
    fillColor = mark.fill?.cgColour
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
    case .figure(let figure): return figure.path(in: outline(in: figure.rect))
    case .text, .answer, .signature, .stamp, .blackout, .place: break
    }
    return path
  }
}
