import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import MarginCore

/// A signature that somebody puts where no blank was found stands on the rule there, fits under the print over it, and
/// lies beside print and not over it.
@Suite("Room for a free signature")
struct RoomToSignTests {
  /// Draws a page, measured from its top left corner, and gives it back with where print is.
  private struct Paper {
    let context: CGContext
    static func line(_ text: String, _ size: CGFloat = 10) -> CTLine {
      let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
      return CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
    }
    /// Its words, without what hangs under them.
    static func area(_ text: String, _ x: CGFloat, _ y: CGFloat) -> CGRect {
      let width = CTLineGetBoundsWithOptions(line(text), .useGlyphPathBounds).maxX
      return CGRect(x: x, y: 792 - y + 0.5, width: width - 0.7, height: 6)
    }
    func write(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 10) {
      context.textPosition = CGPoint(x: x, y: 792 - y)
      CTLineDraw(Self.line(text, size), context)
    }
    func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, dash: [CGFloat] = []) {
      context.setLineWidth(0.6)
      context.setLineDash(phase: 0, lengths: dash)
      context.move(to: CGPoint(x: x, y: 792 - y))
      context.addLine(to: CGPoint(x: x + width, y: 792 - y))
      context.strokePath()
      context.setLineDash(phase: 0, lengths: [])
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
      context.setLineWidth(0.6)
      context.stroke(CGRect(x: x, y: 792 - y - height, width: width, height: height))
    }
  }

  private func packet(_ draw: (Paper) -> Void) throws -> Packet {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    draw(Paper(context: context))
    context.endPDFPage()
    context.closePDF()
    return Packet(try SourceFile(contents: data as Data, from: URL(filePath: "/room.pdf")))
  }

  /// Three times as wide as high, with something hanging under its line.
  private func name(hanging: CGFloat = 0) throws -> Signature {
    try #require(
      Signature(
        [
          [(0, 40 - hanging), (30, 40), (60, 0), (90, 40), (120, 10)].map {
            Signature.Point(x: $0.0, y: $0.1 as CGFloat, width: 1)
          }
        ]
          + (hanging > 0 ? [[.init(x: 50, y: 40, width: 1), .init(x: 50, y: 0, width: 1)]] : []), baseline: hanging))
  }

  /// Where the signature is afterwards, measured from the top: its foot, its top, its left and right end.
  private func put(_ name: Signature, _ page: Page, _ x: CGFloat, _ y: CGFloat) throws -> (foot: CGFloat, frame: CGRect)
  {
    let room = page.roomToSign(name, at: CGPoint(x: x, y: page.size.height - y))
    let mark = Mark.signature(name, on: room.start, height: room.height)
    return (page.size.height - room.start.y, mark.frame)
  }

  @Test("It stands on the rule under the pointer, as high as the room to the print over it")
  func underPrint() throws {
    for (gap, high) in [(CGFloat(24), CGFloat(24)), (32, 32), (90, 40)] {
      let page = try packet { paper in
        paper.write(
          "Whatever breaks is mended by whoever broke it, within two weeks, and nobody waits for long.", 54, 300 - gap)
        paper.line(54, 300, 300)
        paper.write("Signature", 54, 312, 9)
      }.pages[0]
      // Clicked over the rule, on it, and a little under it.
      for y in [300 - min(gap - 4, 14), 299, 303] {
        let (foot, frame) = try put(name(), page, 150, y)
        #expect(abs(foot - 300) < 0.7, "\(gap), \(y)")
        #expect(abs(frame.minX - 150) < 0.5 && frame.height <= high && frame.height > high - 4, "\(gap): \(frame)")
      }
    }
  }

  @Test("Print beside the rule is left free, and the end of the rule as well")
  func besidePrint() throws {
    let page = try packet { paper in
      paper.write("Signature of the applicant", 54, 298)
      paper.line(54, 300, 330)
    }.pages[0]
    let (foot, frame) = try put(name(), page, 100, 296)
    #expect(
      abs(foot - 300) < 0.7 && frame.minX > Paper.area("Signature of the applicant", 54, 298).maxX && frame.height > 38,
      "\(frame)")
    let (_, end) = try put(name(), page, 370, 296)
    #expect(end.maxX < 385 && end.height > 38, "\(end)")
    // What hangs under the line doesn't lie on the words there either, if there is a place without.
    let caption = try packet { paper in
      paper.line(54, 300, 330)
      paper.write("Signature", 54, 309, 9)
    }.pages[0]
    let (_, hanging) = try put(name(hanging: 14), caption, 60, 296)
    #expect(hanging.minX > 90, "\(hanging)")
  }

  @Test("On a rule of dots, and never on the foot of a line of print")
  func dots() throws {
    let words = "Nobody keeps anything on the stairs, and the garden is for everybody who lives here."
    let page = try packet { paper in
      paper.line(54, 300, 300, dash: [1, 2])
      paper.write(words, 54, 400)
    }.pages[0]
    let (foot, _) = try put(name(), page, 100, 290)
    #expect(abs(foot - 300) < 0.7)
    let (_, frame) = try put(name(), page, 100, 398)
    #expect(!frame.intersects(Paper.area(words, 54, 400)) && frame.height > 17.9, "\(frame)")
  }

  @Test("In a box it stays between its lines")
  func box() throws {
    let page = try packet { paper in
      paper.box(54, 270, 200, 30)
      paper.write("Sign here", 58, 280, 8)
    }.pages[0]
    let (foot, frame) = try put(name(), page, 120, 290)
    #expect(abs(foot - 300) < 0.9 && frame.maxY < 792 - 270 && frame.maxX < 254 && frame.height > 24, "\(frame)")
  }

  @Test("Without a rule it stands where the pointer is, or else beside the print there")
  func noRule() throws {
    let page = try packet { paper in
      for row in 0..<4 { paper.write("Nobody keeps anything on the stairs.", 54, 300 + CGFloat(row) * 13) }
    }.pages[0]
    let (foot, free) = try put(name(), page, 100, 500)
    #expect(foot == 500 && free.minX == 100 && abs(free.height - 40) < 0.1)
    let (_, beside) = try put(name(), page, 200, 325)
    for row in 0..<4 {
      let line = Paper.area("Nobody keeps anything on the stairs.", 54, 300 + CGFloat(row) * 13)
      #expect(!beside.intersects(line), "\(beside), \(line)")
    }
    #expect(hypot(beside.minX - 200, beside.minY - (792 - 325)) < 70 && beside.height > 17.9)
  }

  @Test("On a page that was turned the rule runs down, and one that runs across is found as it is seen")
  func turned() throws {
    var packet = try packet { paper in
      paper.line(54, 300, 300)
      // Drawn on its side, for whoever turns the page.
      paper.context.setLineWidth(0.6)
      paper.context.move(to: CGPoint(x: 400, y: 100))
      paper.context.addLine(to: CGPoint(x: 400, y: 400))
      paper.context.strokePath()
    }
    packet.turn([packet.pages[0].id])
    let page = packet.pages[0]
    #expect(page.size == CGSize(width: 792, height: 612))
    // It runs from 100 to 400 across now, 400 from the top.
    let (foot, frame) = try put(name(), page, 200, 392)
    #expect(abs(foot - 400) < 0.9 && abs(frame.minX - 200) < 0.5 && frame.height > 39, "\(foot) \(frame)")
  }

  @Test("At the edge of the paper all of it is on it, and print all over still leaves one that can be read")
  func edges() throws {
    let page = try packet { paper in
      for row in 0..<60 {
        paper.write(String(repeating: "everything is full of words here ", count: 5), 0, 10 + CGFloat(row) * 13)
      }
    }.pages[0]
    #expect(try put(name(), page, 300, 400).frame.height > 17.9)
    let empty = try packet { _ in }.pages[0]
    let (_, frame) = try put(name(), empty, 608, 4)
    #expect(
      CGRect(x: 0, y: 0, width: 612, height: 792).insetBy(dx: -0.1, dy: -0.1).contains(frame) && frame.height > 39)
  }
}
