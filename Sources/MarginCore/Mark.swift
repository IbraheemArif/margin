import AppKit
import CoreText

/// Something drawn on a page.
///
/// Marks live here and not inside the PDF. A file can therefore never contain something that the
/// app mistakes for its own mark, and a blackout can't lose its meaning on the way to an export.
public enum Mark: Equatable, Sendable {
  case pen([CGPoint])
  case signature([CGPoint])
  case arrow(from: CGPoint, to: CGPoint)
  case rectangle(CGRect)
  case ellipse(CGRect)
  case highlight(CGRect)
  case note(String, CGRect)
  /// Removed from the copy, not just covered. See `Export`.
  case blackout(CGRect)

  /// A text note with its top left corner near `point`, kept wide enough to read at the page edge.
  public static func note(_ text: String, at point: CGPoint, on page: Page) -> Mark {
    let left = max(0, min(point.x, page.size.width - 120))
    let width = min(230, page.size.width - left)
    let fitted = CTFramesetterSuggestFrameSizeWithConstraints(
      framesetter(for: text), CFRange(), nil,
      CGSize(width: width, height: .greatestFiniteMagnitude), nil)
    let height = ceil(fitted.height) + 4
    return .note(text, CGRect(x: left, y: point.y - height, width: width, height: height))
  }

  var isBlackout: Bool {
    if case .blackout = self { true } else { false }
  }

  /// False for a mark that would show nothing, or whose place on the page can't be known.
  func isUsable(on size: CGSize) -> Bool {
    let page = CGRect(origin: .zero, size: size)
    return switch self {
    case .pen(let points), .signature(let points):
      points.count > 1 && points.allSatisfy { $0.x.isFinite && $0.y.isFinite }
    case .arrow(let a, let b):
      a != b && [a.x, a.y, b.x, b.y].allSatisfy(\.isFinite)
    case .note(let text, let rect):
      !text.isEmpty && Self.isUsable(rect) && rect.intersects(page)
    case .rectangle(let rect), .ellipse(let rect), .highlight(let rect), .blackout(let rect):
      Self.isUsable(rect) && rect.intersects(page)
    }
  }

  private static func isUsable(_ rect: CGRect) -> Bool {
    [rect.minX, rect.minY, rect.maxX, rect.maxY].allSatisfy(\.isFinite) && !rect.isEmpty
  }

  // MARK: Drawing

  private static let rust = CGColor(srgbRed: 180 / 255, green: 72 / 255, blue: 50 / 255, alpha: 1)
  private static let ink = CGColor(srgbRed: 29 / 255, green: 51 / 255, blue: 48 / 255, alpha: 1)
  private static let yellow = CGColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 0.4)

  public func draw(in context: CGContext) {
    context.saveGState()
    defer { context.restoreGState() }
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setStrokeColor(Self.rust)
    context.setLineWidth(2.6)

    switch self {
    case .pen(let points):
      context.addLines(between: points)
      context.strokePath()
    case .signature(let points):
      context.setStrokeColor(Self.ink)
      context.setLineWidth(2)
      context.addLines(between: points)
      context.strokePath()
    case .arrow(let tail, let tip):
      let angle = atan2(tip.y - tail.y, tip.x - tail.x)
      context.addLines(between: [tail, tip])
      for side in [-0.48, 0.48] {
        context.addLines(between: [
          tip, CGPoint(x: tip.x - 13 * cos(angle + side), y: tip.y - 13 * sin(angle + side)),
        ])
      }
      context.strokePath()
    case .rectangle(let rect):
      context.setLineJoin(.miter)
      context.stroke(rect.insetBy(dx: 1.3, dy: 1.3))
    case .ellipse(let rect):
      context.strokeEllipse(in: rect.insetBy(dx: 1.3, dy: 1.3))
    case .highlight(let rect):
      context.setFillColor(Self.yellow)
      context.fill(rect)
    case .note(let text, let rect):
      context.textMatrix = .identity
      let path = CGPath(rect: rect, transform: nil)
      CTFrameDraw(
        CTFramesetterCreateFrame(Self.framesetter(for: text), CFRange(), path, nil), context)
    case .blackout(let rect):
      context.setFillColor(CGColor(gray: 0, alpha: 1))
      context.fill(rect)
    }
  }

  private static func framesetter(for text: String) -> CTFramesetter {
    CTFramesetterCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [
          .font: NSFont.systemFont(ofSize: 12),
          NSAttributedString.Key(kCTForegroundColorAttributeName as String): rust,
        ]))
  }
}
