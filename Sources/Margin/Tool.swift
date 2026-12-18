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
    case .signature: .signature(points)
    case .arrow: first == last ? nil : .arrow(from: first, to: last)
    case .rectangle: hasArea ? .rectangle(box) : nil
    case .ellipse: hasArea ? .ellipse(box) : nil
    case .highlight: hasArea ? .highlight(box) : nil
    case .blackout: hasArea ? .blackout(box) : nil
    }
  }
}
