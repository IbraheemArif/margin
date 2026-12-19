import Foundation
import MarginCore

enum Tool: String, CaseIterable {
  case navigate = "Navigate"
  case pen = "Pen"
  case highlight = "Highlighter"
  case arrow = "Arrow"
  case rectangle = "Rectangle"
  case ellipse = "Ellipse"
  case note = "Text note"
  case signature = "Signature"
  case blackout = "Mark redaction"

  var symbol: String {
    switch self {
    case .navigate: "hand.raised"
    case .pen: "pencil.tip"
    case .highlight: "highlighter"
    case .arrow: "arrow.up.right"
    case .rectangle: "rectangle"
    case .ellipse: "circle"
    case .note: "textformat"
    case .signature: "signature"
    case .blackout: "rectangle.fill"
    }
  }

  var hint: String {
    switch self {
    case .navigate: "Choose a page from the page strip."
    case .pen: "Drag to draw a pen stroke."
    case .highlight: "Drag over the area to highlight."
    case .arrow: "Drag from tail to arrowhead."
    case .rectangle: "Drag between opposite corners."
    case .ellipse: "Drag a box around the area to circle."
    case .note: "Click a page to place a text note."
    case .signature: "Draw a signature with the pointer."
    case .blackout: "Drag over private content. Export a clean image-only PDF to remove it."
    }
  }

  /// The mark a drag makes, or nil for a click or a drag too small to be meant.
  func mark(from points: [CGPoint]) -> Mark? {
    guard let first = points.first, let last = points.last, points.count > 1 else { return nil }
    let box = CGRect(
      x: min(first.x, last.x), y: min(first.y, last.y),
      width: abs(first.x - last.x), height: abs(first.y - last.y))
    let hasArea = box.width >= 2 && box.height >= 2
    return switch self {
    case .navigate, .note: nil
    case .pen: .pen(points)
    case .signature:
      Signature([points.map { Signature.Point(x: $0.x, y: $0.y, width: 2) }]).map { drawn in
        let left = points.map(\.x).min() ?? 0
        let (low, high) = (points.map(\.y).min() ?? 0, points.map(\.y).max() ?? 0)
        // It takes in the width of the line, which reaches 1 further on each side.
        return .signature(drawn, on: CGPoint(x: left - 1, y: low - 1), height: high - low + 2)
      }
    case .arrow: first == last ? nil : .arrow(from: first, to: last)
    case .rectangle: hasArea ? .box(box) : nil
    case .ellipse: hasArea ? .circle(box) : nil
    case .highlight: .highlighter(points)
    case .blackout: hasArea ? .blackout(box) : nil
    }
  }
}
