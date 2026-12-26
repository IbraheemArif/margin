import CoreGraphics
import CoreText

extension Mark.Ink {
  /// Where each is used is in docs/DESIGN.md.
  public var colour: CGColor {
    switch self {
    case .pencil: CGColor(srgbRed: 180 / 255, green: 72 / 255, blue: 50 / 255, alpha: 1)
    case .pen: CGColor(srgbRed: 35 / 255, green: 50 / 255, blue: 74 / 255, alpha: 1)
    case .blue: CGColor(srgbRed: 63 / 255, green: 102 / 255, blue: 166 / 255, alpha: 1)
    case .black: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    case .yellow: CGColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 1)
    }
  }
}

extension Mark {
  /// The lengths of the dashes and of what is between them. Nil if the line is whole.
  public var dashes: [CGFloat]? {
    guard isDashed == true else { return nil }
    return switch kind {
    case .line, .arrow, .box, .circle, .figure: [max(width * 3.2, 4), max(width * 2.2, 3)]
    default: nil
    }
  }

  /// Whether it lies on the page like ink on print, which then stays as dark as it is. Drawn over the letters it would
  /// make them paler.
  public var isLikeInk: Bool {
    switch kind {
    case .highlighter, .highlight: true
    default: false
    }
  }

  public func draw(in context: CGContext) {
    context.saveGState()
    defer { context.restoreGState() }
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setStrokeColor(ink.colour)
    context.setFillColor(ink.colour)
    context.setLineWidth(width)
    if isLikeInk { context.setBlendMode(.multiply) }
    if let fill, let closed = closedPath {
      context.setFillColor(fill.colour)
      context.addPath(closed)
      context.fillPath()
      context.setFillColor(ink.colour)
    }
    if let dashes {
      context.setLineCap(.butt)
      context.setLineDash(phase: 0, lengths: dashes)
    }

    switch kind {
    case .pen(let stroke):
      context.addPath(stroke.path)
      context.strokePath()
    case .highlighter(let stroke):
      // See-through as a whole, so it isn't darker where the line crosses itself.
      context.setAlpha(0.4)
      context.setLineCap(.butt)
      context.addPath(stroke.path)
      context.strokePath()
    case .highlight(let words):
      context.setAlpha(0.4)
      context.addPath(words.path)
      context.fillPath(using: .winding)
    case .line(let a, let b):
      context.addLines(between: [a, b])
      context.strokePath()
    case .arrow(let tail, let tip):
      context.addLines(between: [tail, tip])
      context.strokePath()
      // The tip itself is always whole.
      context.setLineDash(phase: 0, lengths: [])
      context.setLineCap(.round)
      for barb in arrowBarbs(tail, tip) { context.addLines(between: [tip, barb]) }
      context.strokePath()
    case .box(let rect):
      context.setLineJoin(.miter)
      context.stroke(outline(in: rect))
    case .circle(let rect):
      context.strokeEllipse(in: outline(in: rect))
    case .figure(let figure):
      context.setLineJoin(.round)
      context.addPath(figure.path(in: outline(in: figure.rect)))
      context.strokePath()
    case .stamp(let stamp): stamp.draw(in: context, colour: ink.colour)
    case .text(let note):
      let box = note.turn.size(note.frame.size)
      context.concatenate(note.turn.placing(box, in: note.frame))
      context.textMatrix = .identity
      if let ground = note.ground {
        context.setFillColor(ground.colour)
        context.fill(CGRect(origin: .zero, size: box).insetBy(dx: -2, dy: 0))
      }
      let setter = Lettering.framesetter(
        note.text, size: note.size, note.look, note.alignment, pitch: note.pitch,
        colour: note.look?.colour?.colour ?? ink.colour)
      let path = CGPath(rect: CGRect(origin: .zero, size: box), transform: nil)
      CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), path, nil), context)
    case .answer(let answer): draw(answer, in: context)
    case .signature(let placed):
      let box = placed.turn.size(placed.frame.size)
      context.concatenate(placed.turn.placing(box, in: placed.frame))
      let size = placed.signature.size
      context.scaleBy(x: box.width / size.width, y: box.height / size.height)
      context.addPath(placed.signature.outline)
      context.fillPath(using: .winding)
    case .blackout(let blackout):
      guard let paper = blackout.paper else {
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(blackout.area)
        return
      }
      // With soft edges, a trace of the letters under it would be left along them.
      context.setShouldAntialias(false)
      context.setFillColor(paper.colour)
      context.fill(blackout.area)
    case .place: break
    }
  }

  private func draw(_ answer: Answer, in context: CGContext) {
    switch answer.place {
    case .letters(let runs, let size, let angle):
      for run in runs {
        context.saveGState()
        context.translateBy(x: run.origin.x, y: run.origin.y)
        context.concatenate(answer.turn.aboutOrigin)
        context.rotate(by: angle)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(
          CTLineCreateWithAttributedString(
            Lettering.attributed(
              run.text, size: size, answer.look, colour: answer.look?.colour?.colour ?? ink.colour)), context)
        context.restoreGState()
      }
    case .tick(let box):
      let upright = answer.turn.size(box.size)
      context.concatenate(answer.turn.placing(upright, in: box))
      context.setLineWidth(max(min(upright.width, upright.height) * 0.13, 0.5))
      context.addLines(
        between: [(0.2, 0.5), (0.42, 0.24), (0.82, 0.8)].map {
          CGPoint(x: upright.width * $0.0, y: upright.height * $0.1)
        })
      context.strokePath()
    }
  }
}

extension QuarterTurn {
  /// From an upright box of `size` at (0, 0) to `frame`, which it fills after the turn.
  func placing(_ size: CGSize, in frame: CGRect) -> CGAffineTransform {
    transform(on: size)
      .concatenating(CGAffineTransform(translationX: frame.minX, y: frame.minY))
  }
}
