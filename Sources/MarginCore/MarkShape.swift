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
    case .figure(let figure): figure.rect
    case .stamp(let stamp): stamp.rect
    case .text(let note): note.frame
    case .answer(let answer): answer.area
    case .signature(let placed): placed.frame
    case .blackout(let blackout): blackout.area
    case .place(let area): area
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

  /// How far `point` is from the ink or the words, or from the area for signatures and black. Boxes
  /// and circles count as their outline only, so what is inside one can still be clicked.
  public func distance(to point: CGPoint) -> CGFloat {
    func fromLine(_ points: [CGPoint]) -> CGFloat {
      let nearest = zip(points, points.dropFirst()).map { point.distance(toSegment: $0, $1) }.min()
      return max((nearest ?? .infinity) - width / 2, 0)
    }
    // What is filled can be taken anywhere.
    if fill != nil, let closed = closedPath, closed.contains(point) { return 0 }
    switch kind {
    case .pen(let stroke), .highlighter(let stroke): return fromLine(stroke.points)
    case .figure(let figure): return fromLine(figure.path(in: outline(in: figure.rect)).points)
    case .highlight(let words): return words.areas.map { $0.distance(to: point) }.min() ?? .infinity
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
    case .text(let note): return note.lineAreas.map { $0.distance(to: point) }.min() ?? .infinity
    // A word across the whole page is only taken near its middle, or nothing under it could be reached.
    case .stamp(let stamp):
      let area = stamp.hasFrame ? frame : frame.insetBy(dx: frame.width * 0.42, dy: frame.height * 0.42)
      return area.distance(to: point)
    case .answer, .signature, .blackout, .place: return frame.distance(to: point)
    }
  }

  /// The middle of the line of a shape that can be filled.
  public var closedPath: CGPath? {
    switch kind {
    case .box(let rect): CGPath(rect: outline(in: rect), transform: nil)
    case .circle(let rect): CGPath(ellipseIn: outline(in: rect), transform: nil)
    case .figure(let figure): figure.path(in: outline(in: figure.rect))
    default: nil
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
    public var side: (x: Int, y: Int) {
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
    case .answer, .place: return [:]
    // The height of a text follows from its width, and a signature keeps its proportions.
    case .text(let note): choice = note.turn.isOnItsSide ? [.bottom, .top] : [.left, .right]
    case .signature, .stamp: choice = [.bottomLeft, .bottomRight, .topRight, .topLeft]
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
  ///
  /// - Parameters:
  ///   - keepingShape: Keeps the proportions, as signatures always do.
  ///   - page: The size of a page that it can't be pulled out of.
  public func resized(
    _ handle: Handle, to point: CGPoint, keepingShape: Bool = false, on page: CGSize? = nil
  ) -> Mark {
    guard handles[handle] != nil, point.x.isFinite, point.y.isFinite else { return self }
    let point = page.map { point.kept(on: $0) } ?? point
    var mark = self
    switch kind {
    case .highlight(let words): mark.kind = .highlight(words.stretched(handle, to: point))
    case .line(let a, let b):
      mark.kind = handle == .start ? .line(from: point, to: b) : .line(from: a, to: point)
    case .arrow(let a, let b):
      mark.kind = handle == .start ? .arrow(from: point, to: b) : .arrow(from: a, to: point)
    case .text(var note):
      let frame = resize(
        note.frame, handle, to: point, least: TextNote.leastWidth, isFixed: false, on: page)
      guard frame != note.frame else { return self }
      (note.frame, note.followsWords) = (frame, false)
      note.fit()
      mark.kind = .text(note)
    case .signature(var placed):
      placed.frame = resize(
        placed.frame, handle, to: point, least: 6, isFixed: true, on: page)
      mark.kind = .signature(placed)
    case .pen(let stroke):
      mark.kind = .pen(resize(stroke, handle, to: point, keepingShape, on: page))
    case .highlighter(let stroke):
      mark.kind = .highlighter(resize(stroke, handle, to: point, keepingShape, on: page))
    case .box(let rect):
      mark.kind = .box(
        resize(
          rect, handle, to: point, least: max(width * 2, 4), isFixed: keepingShape, on: page))
    case .circle(let rect):
      mark.kind = .circle(
        resize(
          rect, handle, to: point, least: max(width * 2, 4), isFixed: keepingShape, on: page))
    case .stamp(var stamp):
      stamp.rect = resize(stamp.rect, handle, to: point, least: 12, isFixed: true, on: page)
      mark.kind = .stamp(stamp)
    case .figure(var figure):
      figure.rect = resize(
        figure.rect, handle, to: point, least: max(width * 4, 8), isFixed: keepingShape, on: page)
      mark.kind = .figure(figure)
    case .blackout(var blackout):
      blackout.area = resize(
        blackout.area, handle, to: point, least: 2, isFixed: keepingShape, on: page)
      mark.kind = .blackout(blackout)
    case .answer, .place: break
    }
    return mark
  }

  private func resize(
    _ rect: CGRect, _ handle: Handle, to point: CGPoint, least: CGFloat, isFixed: Bool,
    on page: CGSize?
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
      var scale = max((right - left) / rect.width, (top - bottom) / rect.height)
      if let page {
        // The side that doesn't lead mustn't leave the page either.
        let room = min(
          (x < 0 ? rect.maxX : page.width - rect.minX) / rect.width,
          (y < 0 ? rect.maxY : page.height - rect.minY) / rect.height)
        scale = min(scale, max(room, 1))
      }
      if x < 0 { left = right - rect.width * scale } else { right = left + rect.width * scale }
      if y < 0 { bottom = top - rect.height * scale } else { top = bottom + rect.height * scale }
    }
    return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
  }

  private func resize(
    _ stroke: Stroke, _ handle: Handle, to point: CGPoint, _ keepingShape: Bool, on page: CGSize?
  ) -> Stroke {
    let old = stroke.points.bounds
    let new = resize(old, handle, to: point, least: 4, isFixed: keepingShape, on: page)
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
    case .stamp(var stamp):
      stamp.turn = stamp.turn + turn
      mark.kind = .stamp(stamp)
    case .figure(var figure):
      figure.turn = figure.turn + turn
      mark.kind = .figure(figure)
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
    case .stamp(var stamp):
      stamp.rect = rect(stamp.rect)
      mark.kind = .stamp(stamp)
    case .figure(var figure):
      figure.rect = rect(figure.rect)
      mark.kind = .figure(figure)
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
    case .place(let area): mark.kind = .place(rect(area))
    }
    return mark
  }

  /// The same mark over a place where it hasn't lain before. Nobody has read yet what is under it there, and what was under
  /// it elsewhere would be wrong. Black that says nothing is read whenever something is about to leave.
  var elsewhere: Mark {
    guard case .blackout(var cover) = kind, cover.text != nil else { return self }
    cover.text = nil
    var mark = self
    mark.kind = .blackout(cover)
    return mark
  }

  /// The same mark, moved back so far that all of it lies on the page, if it fits there. A text that
  /// is as wide as its words ends its lines where this paper ends.
  public func whole(on size: CGSize) -> Mark { set(on: size).kept(on: size, isWhole: true) }

  /// How far some marks can go together, each on a page of its size. Where the first of them reaches
  /// the edge all of them stop, so that they go on lying beside each other as they do.
  static func way(_ way: CGSize, for marks: [(mark: Mark, page: CGSize)]) -> CGSize {
    var back = CGSize.zero
    for (mark, page) in marks {
      let own = mark.moved(by: way.width, way.height).set(on: page).wayBack(to: page, isWhole: true)
      if abs(own.width) > abs(back.width) { back.width = own.width }
      if abs(own.height) > abs(back.height) { back.height = own.height }
    }
    return CGSize(width: way.width + back.width, height: way.height + back.height)
  }

  private func set(on size: CGSize) -> Mark {
    guard case .text(let note) = kind, note.followsWords else { return self }
    var mark = self
    mark.kind = .text(note.asWideAsItsWords(on: size))
    return mark
  }

  /// The same mark, moved back if it would leave the page. Text is kept on it whole if it fits, so
  /// that typing near the foot of a page doesn't run off it.
  func kept(on size: CGSize) -> Mark { kept(on: size, isWhole: isText) }

  private func kept(on size: CGSize, isWhole: Bool) -> Mark {
    let back = wayBack(to: size, isWhole: isWhole)
    return back == .zero ? self : moved(by: back.width, back.height)
  }

  private func wayBack(to size: CGSize, isWhole: Bool) -> CGSize {
    let area = frame
    guard [area.minX, area.minY, area.maxX, area.maxY].allSatisfy(\.isFinite) else { return .zero }
    func shift(_ low: CGFloat, _ high: CGFloat, _ room: CGFloat) -> CGFloat {
      // Otherwise enough to get hold of it again.
      let least = isWhole && high - low <= room ? high - low : min(high - low, 12, room)
      if high < least { return least - high }
      if low > room - least { return room - least - low }
      return 0
    }
    return CGSize(
      width: shift(area.minX, area.maxX, size.width),
      height: shift(area.minY, area.maxY, size.height))
  }

  private var isText: Bool {
    if case .text = kind { true } else { false }
  }
}

extension [Mark] {
  /// All of them somewhere else on a page, lying beside each other as they do.
  public func moved(by way: CGSize, on page: CGSize) -> [Mark] {
    let way = Mark.way(way, for: map { ($0, page) })
    return map { $0.moved(by: way.width, way.height).whole(on: page) }
  }
}

extension CGRect {
  /// How far a place is from this area. 0 inside of it.
  public func distance(to point: CGPoint) -> CGFloat {
    hypot(max(minX - point.x, point.x - maxX, 0), max(minY - point.y, point.y - maxY, 0))
  }
}

extension CGPoint {
  /// The nearest place on a page. `inset` is how far it has to stay from its edge, such as half the
  /// width of a line.
  public func kept(on page: CGSize, inset: CGFloat = 0) -> CGPoint {
    let room = CGRect(origin: .zero, size: page).insetBy(
      dx: min(inset, page.width / 2), dy: min(inset, page.height / 2))
    return CGPoint(x: min(max(x, room.minX), room.maxX), y: min(max(y, room.minY), room.maxY))
  }
}
