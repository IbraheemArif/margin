import AppKit
import MarginCore

@MainActor
protocol PageCanvasDelegate: AnyObject {
  func canvas(_ canvas: PageCanvas, didDraw points: [CGPoint])
  func canvas(_ canvas: PageCanvas, didClickAt point: CGPoint)
}

/// Shows one page and turns drags into points on it.
final class PageCanvas: NSView {
  weak var delegate: PageCanvasDelegate?
  var page: Page? { didSet { needsDisplay = true } }
  var tool = Tool.navigate
  private var points: [CGPoint] = [] { didSet { needsDisplay = true } }

  override var acceptsFirstResponder: Bool { true }

  private var pageFrame: CGRect {
    guard let size = page?.size else { return .zero }
    let scale = min((bounds.width - 44) / size.width, (bounds.height - 36) / size.height)
    guard scale > 0 else { return .zero }
    let (width, height) = (size.width * scale, size.height * scale)
    return CGRect(
      x: (bounds.width - width) / 2, y: (bounds.height - height) / 2, width: width, height: height)
  }

  override func draw(_ dirtyRect: NSRect) {
    NSColor(hex: 0xD7DFD9).setFill()
    bounds.fill()
    let frame = pageFrame
    guard let page, !frame.isEmpty, let context = NSGraphicsContext.current?.cgContext else {
      return
    }
    context.saveGState()
    context.setShadow(
      offset: CGSize(width: 0, height: -2), blur: 7,
      color: NSColor.black.withAlphaComponent(0.18).cgColor)
    context.setFillColor(.white)
    context.fill(frame)
    context.restoreGState()

    context.saveGState()
    context.clip(to: frame)
    context.translateBy(x: frame.minX, y: frame.minY)
    context.scaleBy(x: frame.width / page.size.width, y: frame.height / page.size.height)
    page.draw(in: context)
    let mark = tool.mark(from: points)
    if let blackout = mark?.blackout {
      // Only an outline while dragging, so you can see what you are about to cover.
      context.setStrokeColor(.black)
      context.stroke(blackout.area, width: 2.5)
    } else {
      mark?.draw(in: context)
    }
    context.restoreGState()
  }

  private func pagePoint(_ event: NSEvent) -> CGPoint? {
    let frame = pageFrame
    guard let page, !frame.isEmpty else { return nil }
    let place = convert(event.locationInWindow, from: nil)
    return CGPoint(
      x: min(max((place.x - frame.minX) / frame.width, 0), 1) * page.size.width,
      y: min(max((place.y - frame.minY) / frame.height, 0), 1) * page.size.height)
  }

  override func mouseDown(with event: NSEvent) {
    guard tool != .navigate, let point = pagePoint(event),
      pageFrame.contains(convert(event.locationInWindow, from: nil))
    else { return }
    window?.makeFirstResponder(self)
    if tool == .note {
      delegate?.canvas(self, didClickAt: point)
    } else {
      points = [point]
    }
  }

  override func mouseDragged(with event: NSEvent) {
    guard !points.isEmpty, let point = pagePoint(event) else { return }
    points.append(point)
  }

  override func mouseUp(with event: NSEvent) {
    guard !points.isEmpty else { return }
    if let point = pagePoint(event) { points.append(point) }
    let drawn = points
    points = []
    delegate?.canvas(self, didDraw: drawn)
  }
}
