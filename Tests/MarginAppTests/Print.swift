import AppKit
import CoreGraphics

// Papers that people sign, drawn on the spot for the tests about whose line is whose. Nobody in them exists.

/// A page to draw on, measured from its top left corner.
struct Print {
  let context: CGContext
  static let size = CGSize(width: 612, height: 792)

  func write(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 10, bold: Bool = false) {
    let font = NSFont(name: bold ? "Helvetica-Bold" : "Helvetica", size: size) ?? .systemFont(ofSize: size)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    context.textPosition = CGPoint(x: x, y: Self.size.height - y)
    CTLineDraw(line, context)
  }
  func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
    context.setLineWidth(0.7)
    context.move(to: CGPoint(x: x, y: Self.size.height - y))
    context.addLine(to: CGPoint(x: x + width, y: Self.size.height - y))
    context.strokePath()
  }
  func upright(_ x: CGFloat, _ y: CGFloat, _ height: CGFloat) {
    context.setLineWidth(0.7)
    context.move(to: CGPoint(x: x, y: Self.size.height - y))
    context.addLine(to: CGPoint(x: x, y: Self.size.height - y - height))
    context.strokePath()
  }
  /// Words in front of a line.
  func row(_ words: String, _ y: CGFloat, from x: CGFloat = 54, line start: CGFloat = 160, to end: CGFloat = 400) {
    write(words, x, y)
    line(start, y + 2, end - start)
  }
  /// A table with a line around each cell.
  func table(_ y: CGFloat, _ columns: [CGFloat], _ rows: [[String]], height: CGFloat = 26) {
    for index in 0...rows.count {
      line(columns[0], y + CGFloat(index) * height, columns[columns.count - 1] - columns[0])
    }
    for x in columns { upright(x, y, CGFloat(rows.count) * height) }
    for (number, row) in rows.enumerated() {
      for (x, text) in zip(columns, row) where !text.isEmpty {
        write(text, x + 6, y + CGFloat(number) * height + 17, 10, bold: number == 0)
      }
    }
  }
  /// A few full lines of print, so that a page has text.
  func text(_ y: CGFloat, _ lines: Int = 3) {
    let all = [
      "The room is kept clean and dry, and whatever breaks is mended within two weeks by whoever broke it.",
      "Nobody keeps anything on the stairs, the garden is for everybody, and the gate is closed at night.",
      "What is written here holds for both sides, and either of them can end it with a month of notice.",
    ]
    for index in 0..<lines { write(all[index % 3], 54, y + CGFloat(index) * 14) }
  }
}

func printed(_ pages: [(Print) -> Void]) -> Data {
  let data = NSMutableData()
  var box = CGRect(origin: .zero, size: Print.size)
  guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil)
  else { return Data() }
  for draw in pages {
    context.beginPDFPage(nil)
    draw(Print(context: context))
    context.endPDFPage()
  }
  context.closePDF()
  return data as Data
}
