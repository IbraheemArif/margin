import AppKit
import CoreText
import MarginUI

/// Draws the made-up form: one page, with lines, squares and boxes as a small library would print them.
///
/// Places are measured from the top left corner, the way a person would. All blanks stand on one grid: two columns, and a
/// row every 52 points.
struct PracticePage {
  private static let size = CGSize(width: 612, height: 792)
  private static let left: CGFloat = 54
  private static let right: CGFloat = 558
  /// Where the second column begins. The first one ends 28 before it.
  private static let second: CGFloat = 378
  private static let firstEnd: CGFloat = 350
  private static let row: CGFloat = 52
  private static let square: CGFloat = 20

  private let context: CGContext
  private let words: Words.Practice

  static func pdf(_ words: Words.Practice) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    let facts = [kCGPDFContextTitle: words.title] as CFDictionary
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, facts)
    else { throw CocoaError(.fileWriteUnknown) }
    context.beginPDFPage(nil)
    PracticePage(context: context, words: words).draw()
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  /// What it looks like, for the window that offers it.
  @MainActor static let picture = (try? pdf(Words.current.practice)).flatMap(NSImage.init(data:))

  private func draw() {
    let (left, right, second, firstEnd) = (Self.left, Self.right, Self.second, Self.firstEnd)
    // The foot of a large letter begins a little to the right of its place.
    write(words.title, .title, at: left - 1, 86)
    write(words.library, .label, endingAt: right, 72.5)
    write(words.purpose, .small, endingAt: right, 86)

    var y: CGFloat = 152
    line(words.name, from: left, to: firstEnd, at: y)
    line(words.phone, from: second, to: right, at: y)
    y += Self.row
    line(words.address, from: left, to: right, at: y)
    y += Self.row
    line(words.city, from: left, to: firstEnd, at: y)
    squares(6, words.postcode, from: second, at: y)
    y += Self.row
    line(words.email, from: left, to: right, at: y)
    y += Self.row
    squares(8, words.born, from: left, at: y)
    question(at: y)
    y += Self.row
    rule(from: left, to: right, at: y)
    y += 24
    line(words.reading, from: left, to: right, at: y)

    y += 48
    let panel = CGRect(x: left, y: y, width: right - left, height: 60)
    context.setFillColor(gray: 0.945, alpha: 1)
    context.fill(flipped(panel))
    write(words.oldNumber, .text, at: left + 16, y + 26)
    write(words.blackOut, .small, at: left + 16, y + 43)

    y = 632
    line(words.signature, from: left, to: firstEnd, at: y)
    line(words.date, from: second, to: right, at: y)
    write(words.foot, .foot, at: left, 738)
  }

  // MARK: Blanks

  private func line(_ name: String, from start: CGFloat, to end: CGFloat, at y: CGFloat) {
    rule(from: start, to: end, at: y)
    write(name, .label, at: start, y + 13)
  }

  private func squares(_ count: Int, _ name: String, from x: CGFloat, at y: CGFloat) {
    box(CGRect(x: x, y: y - Self.square, width: Self.square * CGFloat(count), height: Self.square), columns: count)
    write(name, .label, at: x, y + 13)
  }

  /// The question stands before its boxes, and both end with the column.
  private func question(at y: CGFloat) {
    let (side, gap): (CGFloat, CGFloat) = (11, 6)
    let middle = y - Self.square / 2
    let foot = middle + 3.5
    var x = Self.right
    for answer in [words.no, words.yes] {
      x -= width(of: answer, .label)
      write(answer, .label, at: x, foot)
      x -= gap + side
      box(CGRect(x: x, y: middle - side / 2, width: side, height: side), columns: 1)
      x -= 14
    }
    write(words.mayWeWrite, .label, at: Self.second, foot)
  }

  // MARK: Ink

  private enum Kind {
    case title, text, label, small, foot

    var font: NSFont {
      switch self {
      case .title: DisplayFont.font(size: 33)
      case .text: Self.plain(11)
      case .label: Self.plain(9.5)
      case .small: Self.plain(9)
      case .foot: Self.plain(8)
      }
    }

    var grey: CGFloat {
      switch self {
      case .title, .text, .label: 0.1
      // #5E5E5E on the screen, 5.8 to 1 on the page.
      case .small, .foot: 0.29
      }
    }

    private static func plain(_ size: CGFloat) -> NSFont {
      NSFont(name: "AvenirNext-Regular", size: size) ?? .systemFont(ofSize: size)
    }
  }

  private func set(_ text: String, _ kind: Kind) -> CTLine {
    let font = kind.font
    var facts: [NSAttributedString.Key: Any] = [
      .font: font, .init(kCTForegroundColorAttributeName as String): CGColor(gray: kind.grey, alpha: 1),
    ]
    if kind == .title { facts[.kern] = -font.pointSize * 0.02 }
    return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: facts))
  }

  private func width(of text: String, _ kind: Kind) -> CGFloat {
    CTLineGetTypographicBounds(set(text, kind), nil, nil, nil)
  }

  private func write(_ text: String, _ kind: Kind, at x: CGFloat, _ y: CGFloat) {
    context.textMatrix = .identity
    context.textPosition = CGPoint(x: x, y: Self.size.height - y)
    CTLineDraw(set(text, kind), context)
  }

  private func write(_ text: String, _ kind: Kind, endingAt x: CGFloat, _ y: CGFloat) {
    write(text, kind, at: x - width(of: text, kind), y)
  }

  private func rule(from start: CGFloat, to end: CGFloat, at y: CGFloat) {
    prepareLines()
    context.strokeLineSegments(between: [
      CGPoint(x: start, y: Self.size.height - y), CGPoint(x: end, y: Self.size.height - y),
    ])
  }

  private func box(_ area: CGRect, columns: Int) {
    prepareLines()
    let area = flipped(area)
    context.stroke(area)
    let step = area.width / CGFloat(columns)
    let between = (1..<max(columns, 1)).flatMap { column in
      let x = area.minX + step * CGFloat(column)
      return [CGPoint(x: x, y: area.minY), CGPoint(x: x, y: area.maxY)]
    }
    if !between.isEmpty { context.strokeLineSegments(between: between) }
  }

  private func prepareLines() {
    context.setStrokeColor(gray: 0.3, alpha: 1)
    context.setLineWidth(0.6)
  }

  private func flipped(_ area: CGRect) -> CGRect {
    CGRect(x: area.minX, y: Self.size.height - area.maxY, width: area.width, height: area.height)
  }
}
