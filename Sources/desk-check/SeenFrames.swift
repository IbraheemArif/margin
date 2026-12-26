import AppKit
import DeskKit

/// Some of the pictures that the screen showed, beside each other and as large as they were: the print round the fingers,
/// and the notes beside it.
enum SeenFrames {
  struct Kept {
    let time: Double
    let look: Int
    /// In pixels from the top left of the window.
    let fingers: CGPoint
    let margin: CGFloat
    var picture: CGImage?
  }

  private static let after: [Double] = [0, 40, 80, 120, 170, 230, 300, 400]
  private static let onTheWay = 6
  private static let print = CGSize(width: 760, height: 560)
  private static let notes = CGSize(width: 592, height: 560)

  /// Six on the way, and eight from when the fingers were lifted.
  @MainActor
  static func times(of fingers: SeenFingers) -> [Double] {
    (1...onTheWay).map { fingers.lifted * Double($0) / Double(onTheWay + 1) } + after.map { fingers.lifted + $0 }
  }

  @MainActor
  static func write(_ kept: [Kept], of fingers: SeenFingers, to file: URL) throws {
    let (columns, label) = (4, 40)
    let cell = CGSize(width: print.width + notes.width + 24, height: print.height + CGFloat(label))
    let ways = (onTheWay + columns - 1) / columns
    let rows = ways + (after.count + columns - 1) / columns
    guard
      let context = CGContext(
        data: nil, width: Int(cell.width) * columns, height: Int(cell.height) * rows, bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw SnapshotError.noGraphics }
    context.setFillColor(CGColor(gray: 0.1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    context.interpolationQuality = .none
    for (number, one) in kept.enumerated() {
      let place = number < onTheWay ? number : ways * columns + number - onTheWay
      let (column, row) = (place % columns, place / columns)
      let corner = CGPoint(x: CGFloat(column) * cell.width, y: CGFloat(rows - 1 - row) * cell.height)
      let top = one.fingers.y - print.height / 2
      let parts = [
        CGRect(origin: CGPoint(x: one.fingers.x - print.width / 2, y: top), size: print),
        CGRect(origin: CGPoint(x: one.margin, y: top), size: notes),
      ]
      for (part, x) in zip(parts, [0, print.width + 8]) {
        guard let cut = one.picture?.cropping(to: part.integral) else { continue }
        context.draw(
          cut,
          in: CGRect(
            x: corner.x + x, y: corner.y + part.height - CGFloat(cut.height), width: CGFloat(cut.width),
            height: CGFloat(cut.height)))
      }
      let since = one.time - fingers.lifted
      let words =
        since < 0 ? "\(Int(one.time)) ms, fingers down" : "\(Int(since.rounded())) ms after the fingers were lifted"
      let line = NSAttributedString(
        string: words,
        attributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: 24, weight: .medium), .foregroundColor: NSColor.white,
        ])
      context.textPosition = CGPoint(x: corner.x + 12, y: corner.y + print.height + 11)
      CTLineDraw(CTLineCreateWithAttributedString(line), context)
    }
    guard let image = context.makeImage() else { throw SnapshotError.noGraphics }
    try Snapshot.write(image, to: file)
  }
}
