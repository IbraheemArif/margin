import CoreGraphics

// Where a mark is, and how it is moved, resized and turned. Nothing here changes a page: `Packet`
// does that, and remembers it.

extension Mark {
  /// The area it takes up on the page.
  public var frame: CGRect {
    switch kind {
    case .pen(let stroke), .highlighter(let stroke):
      stroke.points.bounds.insetBy(dx: -width / 2, dy: -width / 2)
    case .highlight(let words): words.areas.reduce(CGRect.null) { $0.union($1) }
    case .line(let a, let b): [a, b].bounds.insetBy(dx: -width / 2, dy: -width / 2)
    case .arrow(let tail, let tip):
      ([tail, tip] + arrowBarbs(tail, tip)).bounds.insetBy(dx: -width / 2, dy: -width / 2)
    case .box(let rect), .circle(let rect): rect
    case .text(let note): note.frame
    case .answer(let answer): answer.area
    case .signature(let placed): placed.frame
    case .blackout(let blackout): blackout.area
    }
  }

  /// The ends of the two short lines that make the tip of an arrow.
  public func arrowBarbs(_ tail: CGPoint, _ tip: CGPoint) -> [CGPoint] {
    let angle = atan2(tip.y - tail.y, tip.x - tail.x)
    // Five times the line looks right, but a short arrow mustn't be all tip.
    let length = min(max(width * 5, 6), tail.distance(to: tip) * 0.6)
    return [-0.48, 0.48].map { side in
      CGPoint(x: tip.x - length * cos(angle + side), y: tip.y - length * sin(angle + side))
    }
  }

  // MARK: Finding it

  /// How far `point` is from the ink, or from the area for words, signatures and black. Boxes and
  /// circles count as their outline only, so what is inside one can still be clicked.
  public func distance(to point: CGPoint) -> CGFloat {
    func fromArea(_ area: CGRect) -> CGFloat {
      hypot(
        max(area.minX - point.x, point.x - area.maxX, 0),
        max(area.minY - point.y, point.y - area.maxY, 0))
    }
    func fromLine(_ points: [CGPoint]) -> CGFloat {
      let nearest = zip(points, points.dropFirst()).map { point.distance(toSegment: $0, $1) }.min()
      return max((nearest ?? .infinity) - width / 2, 0)
    }
    switch kind {
    case .pen(let stroke), .highlighter(let stroke): return fromLine(stroke.points)
    case .highlight(let words): return words.areas.map(fromArea).min() ?? .infinity
    case .line(let a, let b): return fromLine([a, b])
    case .arrow(let tail, let tip):
      let barbs = arrowBarbs(tail, tip)
      return min(fromLine([tail, tip]), fromLine([barbs[0], tip, barbs[1]]))
    case .box(let rect):
      let middle = outline(in: rect)
      return fromLine([
        CGPoint(x: middle.minX, y: middle.minY), CGPoint(x: middle.maxX, y: middle.minY),
        CGPoint(x: middle.maxX, y: middle.maxY), CGPoint(x: middle.minX, y: middle.maxY),
        CGPoint(x: middle.minX, y: middle.minY),
      ])
    case .circle(let rect):
      let middle = outline(in: rect)
      return fromLine(
        (0...72).map { step in
          let angle = CGFloat(step) / 72 * 2 * .pi
          return CGPoint(
            x: middle.midX + middle.width / 2 * cos(angle),
            y: middle.midY + middle.height / 2 * sin(angle))
        })
    case .text, .answer, .signature, .blackout: return fromArea(frame)
    }
  }

  /// The middle of the line of a box or circle, which is drawn inside its rect.
  public func outline(in rect: CGRect) -> CGRect {
    rect.insetBy(dx: min(width, rect.width) / 2, dy: min(width, rect.height) / 2)
  }

  // MARK: Handles

  public enum Handle: String, Sendable, CaseIterable {
    case bottomLeft, bottom, bottomRight, right, topRight, top, topLeft, left
    /// Of a line or an arrow, or of highlighted words.
    case start, end

    /// Which way it lies from the middle.
    fileprivate var side: (x: Int, y: Int) {
      switch self {
      case .bottomLeft: (-1, -1)
      case .bottom: (0, -1)
      case .bottomRight: (1, -1)
      case .right: (1, 0)
      case .topRight: (1, 1)
      case .top: (0, 1)
      case .topLeft: (-1, 1)
      case .left: (-1, 0)
      case .start, .end: (0, 0)
      }
    }
  }

  /// The places to take hold of it for changing its size. An answer has none: its blank decides.
  public var handles: [Handle: CGPoint] {
    let choice: [Handle]
    switch kind {
    case .line(let a, let b), .arrow(let a, let b): return [.start: a, .end: b]
    case .highlight(let words):
      return words.corners.map { [.start: $0.start, .end: $0.end] } ?? [:]
    case .answer: return [:]
    // The height of a text follows from its width, and a signature keeps its proportions.
    case .text(let note): choice = note.turn.isOnItsSide ? [.bottom, .top] : [.left, .right]
    case .signature: choice = [.bottomLeft, .bottomRight, .topRight, .topLeft]
    default: choice = Handle.allCases.filter { $0.side != (0, 0) }
    }
    let area = handleFrame
    return Dictionary(
      uniqueKeysWithValues: choice.map { handle in
        (
          handle,
          CGPoint(
            x: area.midX + area.width / 2 * CGFloat(handle.side.x),
            y: area.midY + area.height / 2 * CGFloat(handle.side.y))
        )
      })
  }

  private var handleFrame: CGRect {
    switch kind {
    case .pen(let stroke), .highlighter(let stroke): stroke.points.bounds
    default: frame
    }
  }

  /// The handle nearest to `point`, if one is that near. Divide `tolerance` by the zoom.
  public func handle(at point: CGPoint, within tolerance: CGFloat = 7) -> Handle? {
    handles.map { (handle: $0.key, distance: $0.value.distance(to: point)) }
      .filter { $0.distance <= tolerance }
      .min { ($0.distance, $0.handle.rawValue) < ($1.distance, $1.handle.rawValue) }?
      .handle
  }

  /// The mark after `handle` was dragged to `point`. The opposite side stays where it is.
  /// `keepingShape` keeps the proportions, as signatures always do.
  public func resized(_ handle: Handle, to point: CGPoint, keepingShape: Bool = false) -> Mark {
    guard handles[handle] != nil, point.x.isFinite, point.y.isFinite else { return self }
    var mark = self
    switch kind {
    case .highlight(let words): mark.kind = .highlight(words.stretched(handle, to: point))
    case .line(let a, let b):
      mark.kind = handle == .start ? .line(from: point, to: b) : .line(from: a, to: point)
    case .arrow(let a, let b):
      mark.kind = handle == .start ? .arrow(from: point, to: b) : .arrow(from: a, to: point)
    case .text(var note):
      note.frame = resize(note.frame, handle, to: point, least: TextNote.leastWidth, isFixed: false)
      note.fit()
      mark.kind = .text(note)
    case .signature(var placed):
      placed.frame = resize(placed.frame, handle, to: point, least: 6, isFixed: true)
      mark.kind = .signature(placed)
    case .pen(let stroke):
      mark.kind = .pen(resize(stroke, handle, to: point, keepingShape))
    case .highlighter(let stroke):
      mark.kind = .highlighter(resize(stroke, handle, to: point, keepingShape))
    case .box(let rect):
      mark.kind = .box(
        resize(rect, handle, to: point, least: max(width * 2, 4), isFixed: keepingShape))
    case .circle(let rect):
      mark.kind = .circle(
        resize(rect, handle, to: point, least: max(width * 2, 4), isFixed: keepingShape))
    case .blackout(var blackout):
      blackout.area = resize(blackout.area, handle, to: point, least: 2, isFixed: keepingShape)
      mark.kind = .blackout(blackout)
    case .answer: break
    }
    return mark
  }

  private func resize(
    _ rect: CGRect, _ handle: Handle, to point: CGPoint, least: CGFloat, isFixed: Bool
  ) -> CGRect {
    let (x, y) = handle.side
    // The side that isn't dragged stays, and the dragged one can't be pulled past it.
    func span(_ low: CGFloat, _ high: CGFloat, _ side: Int, _ place: CGFloat) -> (
      CGFloat, CGFloat
    ) {
      switch side {
      case -1: (min(place, high - min(least, high - low)), high)
      case 1: (low, max(place, low + min(least, high - low)))
      default: (low, high)
      }
    }
    var (left, right) = span(rect.minX, rect.maxX, x, point.x)
    var (bottom, top) = span(rect.minY, rect.maxY, y, point.y)
    if isFixed, x != 0, y != 0, rect.width > 0, rect.height > 0 {
      let scale = max((right - left) / rect.width, (top - bottom) / rect.height)
      if x < 0 { left = right - rect.width * scale } else { right = left + rect.width * scale }
      if y < 0 { bottom = top - rect.height * scale } else { top = bottom + rect.height * scale }
    }
    return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
  }

  private func resize(
    _ stroke: Stroke, _ handle: Handle, to point: CGPoint, _ keepingShape: Bool
  ) -> Stroke {
    let old = stroke.points.bounds
    let new = resize(old, handle, to: point, least: 4, isFixed: keepingShape)
    return Stroke(
      stroke.points.map { point in
        // A line that is perfectly level has no height to stretch.
        CGPoint(
          x: old.width > 0 ? new.minX + (point.x - old.minX) / old.width * new.width : point.x,
          y: old.height > 0 ? new.minY + (point.y - old.minY) / old.height * new.height : point.y)
      })
  }

  // MARK: Moving and turning

  public func moved(by x: CGFloat, _ y: CGFloat) -> Mark {
    mapped(by: CGAffineTransform(translationX: x, y: y))
  }

  /// The mark after the page of `size` under it was turned.
  func turned(_ turn: QuarterTurn, on size: CGSize) -> Mark {
    var mark = mapped(by: turn.transform(on: size))
    switch mark.kind {
    case .highlight(var words):
      words.turn = words.turn + turn
      mark.kind = .highlight(words)
    case .text(var note):
      note.turn = note.turn + turn
      mark.kind = .text(note)
    case .answer(var answer):
      answer.turn = answer.turn + turn
      mark.kind = .answer(answer)
    case .signature(var placed):
      placed.turn = placed.turn + turn
      mark.kind = .signature(placed)
    default: break
    }
    return mark
  }

  /// Only for moves and quarter turns, which leave upright rects upright.
  private func mapped(by change: CGAffineTransform) -> Mark {
    mapped({ $0.applying(change) }, rect: { $0.applying(change) })
  }

  /// The mark on a page whose content was moved about by `move`, such as a straightened scan.
  ///
  /// Areas grow to hold all of where their corners went, so what was under a black area still is.
  /// Words and signatures keep their size and go where their middle went.
  func followed(_ move: (CGPoint) -> CGPoint) -> Mark {
    let keepsSize =
      switch kind {
      case .text, .signature: true
      default: false
      }
    return mapped(move) { rect in
      if keepsSize {
        let middle = move(CGPoint(x: rect.midX, y: rect.midY))
        return CGRect(
          x: middle.x - rect.width / 2, y: middle.y - rect.height / 2, width: rect.width,
          height: rect.height)
      }
      return [
        CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
        CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
      ].map(move).bounds
    }
  }

  private func mapped(_ move: (CGPoint) -> CGPoint, rect: (CGRect) -> CGRect) -> Mark {
    var mark = self
    switch kind {
    case .pen(let stroke): mark.kind = .pen(Stroke(stroke.points.map(move)))
    case .highlighter(let stroke): mark.kind = .highlighter(Stroke(stroke.points.map(move)))
    case .highlight(var words):
      words.areas = words.areas.map(rect)
      mark.kind = .highlight(words)
    case .line(let a, let b): mark.kind = .line(from: move(a), to: move(b))
    case .arrow(let a, let b): mark.kind = .arrow(from: move(a), to: move(b))
    case .box(let area): mark.kind = .box(rect(area))
    case .circle(let area): mark.kind = .circle(rect(area))
    case .text(var note):
      note.frame = rect(note.frame)
      mark.kind = .text(note)
    case .answer(var answer):
      answer.area = rect(answer.area)
      switch answer.place {
      case .letters(let runs, let size, let angle):
        answer.place = .letters(
          runs.map { Answer.Run($0.text, at: move($0.origin)) }, size: size, angle: angle)
      case .tick(let box): answer.place = .tick(rect(box))
      }
      mark.kind = .answer(answer)
    case .signature(var placed):
      placed.frame = rect(placed.frame)
      mark.kind = .signature(placed)
    case .blackout(var blackout):
      blackout.area = rect(blackout.area)
      mark.kind = .blackout(blackout)
    }
    return mark
  }

  /// The same mark, moved back if it would leave the page. Text is kept on it whole if it fits, so
  /// that typing near the foot of a page doesn't run off it.
  func kept(on size: CGSize) -> Mark {
    let area = frame
    guard [area.minX, area.minY, area.maxX, area.maxY].allSatisfy(\.isFinite) else { return self }
    func shift(_ low: CGFloat, _ high: CGFloat, _ room: CGFloat) -> CGFloat {
      // Enough to get hold of it again.
      let least = isText && high - low <= room ? high - low : min(high - low, 12, room)
      if high < least { return least - high }
      if low > room - least { return room - least - low }
      return 0
    }
    let x = shift(area.minX, area.maxX, size.width)
    let y = shift(area.minY, area.maxY, size.height)
    return x == 0 && y == 0 ? self : moved(by: x, y)
  }

  private var isText: Bool {
    if case .text = kind { true } else { false }
  }
}
