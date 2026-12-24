import AppKit
import PDFKit

/// A plain window of another app that only shows a file: the pages of a PDF, a picture, or a text. It is for whoever
/// wants to see what they were sent, or what they are about to send.
@MainActor
final class Viewer {
  let file: URL
  let size: CGSize
  private(set) var offset: CGFloat = 0
  private var pages: [(size: CGSize, draw: (CGContext) -> Void)] = []
  /// Its pages draw nothing without it.
  private var document: PDFDocument?
  private static let gap: CGFloat = 14
  static let bar: CGFloat = 36

  init?(_ file: URL, in room: CGSize) {
    self.file = file
    size = CGSize(width: min(820, room.width - 40), height: room.height - 16)
    let width = size.width - 60
    if let document = PDFDocument(url: file), document.pageCount > 0 {
      self.document = document
      for index in 0..<document.pageCount {
        guard let page = document.page(at: index) else { continue }
        let bounds = page.bounds(for: .cropBox)
        let isTurned = page.rotation % 180 != 0
        let own = isTurned ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        let scale = min(width / max(own.width, 1), 1.6)
        pages.append(
          (
            CGSize(width: own.width * scale, height: own.height * scale),
            { context in
              context.scaleBy(x: scale, y: scale)
              page.draw(with: .cropBox, to: context)
            }
          ))
      }
    } else if let picture = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
      let scale = min(width / CGFloat(picture.width), (size.height - Self.bar - 20) / CGFloat(picture.height), 1)
      let own = CGSize(width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
      pages = [(own, { $0.draw(picture, in: CGRect(origin: .zero, size: own)) })]
    } else if let text = try? String(contentsOf: file, encoding: .utf8) {
      let style = NSMutableParagraphStyle()
      style.lineSpacing = 3
      let words = NSAttributedString(
        string: text,
        attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black, .paragraphStyle: style])
      let room = CGSize(width: width - 60, height: 20_000)
      let height = words.boundingRect(with: room, options: .usesLineFragmentOrigin).height + 60
      pages = [
        (
          CGSize(width: width, height: max(height, size.height - Self.bar - 2 * Self.gap)),
          { [size = CGSize(width: width - 60, height: height - 30)] context in
            let before = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            let top = context.boundingBoxOfClipPath.maxY
            words.draw(
              with: CGRect(x: 30, y: top - size.height - 30, width: size.width, height: size.height),
              options: .usesLineFragmentOrigin)
            NSGraphicsContext.current = before
          }
        )
      ]
    } else {
      return nil
    }
  }

  private var height: CGFloat { pages.reduce(Self.gap) { $0 + $1.size.height + Self.gap } }

  func scroll(_ distance: CGFloat) {
    offset = min(max(offset + distance, 0), max(height - (size.height - Self.bar), 0))
  }

  /// Which page lies at a height of the window.
  func page(at y: CGFloat) -> Int {
    var top = Self.gap - offset + Self.bar
    for (index, page) in pages.enumerated() {
      top += page.size.height + Self.gap
      if y < top { return index + 1 }
    }
    return pages.count
  }

  /// Draws it at a place of a picture that counts from its bottom left.
  func draw(in area: CGRect, of context: CGContext) {
    context.saveGState()
    defer { context.restoreGState() }
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: CGColor(gray: 0, alpha: 0.45))
    let shape = CGPath(roundedRect: area, cornerWidth: 10, cornerHeight: 10, transform: nil)
    context.addPath(shape)
    context.setFillColor(CGColor(gray: 0.86, alpha: 1))
    context.fillPath()
    context.setShadow(offset: .zero, blur: 0, color: nil)
    context.addPath(shape)
    context.clip()
    var top = area.maxY - Self.bar - Self.gap + offset
    for page in pages {
      let place = CGRect(
        x: area.midX - page.size.width / 2, y: top - page.size.height, width: page.size.width, height: page.size.height)
      top = place.minY - Self.gap
      guard place.intersects(area) else { continue }
      context.saveGState()
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fill(place)
      context.clip(to: place)
      context.translateBy(x: place.minX, y: place.minY)
      page.draw(context)
      context.restoreGState()
    }
    let bar = CGRect(x: area.minX, y: area.maxY - Self.bar, width: area.width, height: Self.bar)
    context.setFillColor(CGColor(gray: 0.95, alpha: 1))
    context.fill(bar)
    for (index, colour) in [(1.0, 0.37, 0.34), (0.99, 0.74, 0.18), (0.16, 0.78, 0.25)].enumerated() {
      context.setFillColor(CGColor(srgbRed: colour.0, green: colour.1, blue: colour.2, alpha: 1))
      context.fillEllipse(in: CGRect(x: bar.minX + 14 + CGFloat(index) * 20, y: bar.midY - 6, width: 12, height: 12))
    }
    Lettering.draw(
      file.lastPathComponent, .systemFont(ofSize: 13, weight: .semibold), 0.2,
      middle: CGPoint(x: bar.midX, y: bar.midY), in: context)
  }

  /// The red button, from the top left of the window.
  static let closes = CGRect(x: 8, y: 6, width: 24, height: 24)
}

/// Words on the plain things of the Mac.
@MainActor
enum Lettering {
  static func draw(
    _ words: String, _ font: NSFont, _ gray: CGFloat, middle: CGPoint, most: CGFloat = 600, lines: Int = 1,
    hasShadow: Bool = false, in context: CGContext
  ) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakMode = lines == 1 ? .byTruncatingMiddle : .byWordWrapping
    var looks: [NSAttributedString.Key: Any] = [
      .font: font, .foregroundColor: NSColor(white: gray, alpha: 1), .paragraphStyle: style,
    ]
    if hasShadow {
      let shadow = NSShadow()
      (shadow.shadowBlurRadius, shadow.shadowColor) = (3, NSColor(white: 0, alpha: 0.7))
      shadow.shadowOffset = CGSize(width: 0, height: -1)
      looks[.shadow] = shadow
    }
    let text = NSAttributedString(string: words, attributes: looks)
    let one = text.size()
    let width = min(one.width + 4, most)
    let height =
      lines == 1
      ? one.height
      : min(
        text.boundingRect(with: CGSize(width: width, height: 500), options: .usesLineFragmentOrigin).height,
        one.height * CGFloat(lines) + 1)
    let before = NSGraphicsContext.current
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    text.draw(
      with: CGRect(x: middle.x - width / 2, y: middle.y - height / 2, width: width, height: height),
      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    NSGraphicsContext.current = before
  }
}
