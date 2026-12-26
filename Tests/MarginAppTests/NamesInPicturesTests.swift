import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// A name is blacked out where it is printed, and stands on another page in handwriting that is only a picture. That page
/// has words of its own, so nobody takes it for a scan, and only reading the finished copy can find the name there.
@MainActor
@Suite("Names in pictures on pages with print", .serialized)
struct NamesInPicturesTests {
  /// Where the handwriting is.
  enum Paper: CaseIterable, Sendable {
    /// All of the page is a picture, and a copier has put what it could read under it.
    case scan
    /// A small picture on a printed letter.
    case letter
  }

  private static let name = "Grace Whitlock"
  private static let print = [
    "The rent is paid on the first day of each month", "and the heating is paid by whoever lives there.",
    "Whoever moves out says so three months before", "and leaves the rooms the way they were found.",
    "Small repairs are done by whoever lives there,", "and all others are done within two weeks.",
  ]

  private static func write(
    _ lines: [String], in font: String, _ size: CGFloat, from top: CGFloat, on context: CGContext
  ) {
    let font = CTFontCreateWithName(font as CFString, size, nil)
    for (number, line) in lines.enumerated() {
      context.textPosition = CGPoint(x: 72, y: top - CGFloat(number) * 24)
      let text = NSAttributedString(string: line, attributes: [.init(kCTFontAttributeName as String): font])
      CTLineDraw(CTLineCreateWithAttributedString(text), context)
    }
  }

  /// Black and white, as a copier makes it.
  private static func scanned(_ area: CGRect, _ draw: (CGContext) -> Void) throws -> CGImage {
    let scale: CGFloat = 200 / 72
    let (width, height) = (Int(area.width * scale), Int(area.height * scale))
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(gray: 0, alpha: 1)
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -area.minX, y: -area.minY)
    draw(context)
    let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    for index in 0..<width * height { pixels[index] = pixels[index] < 128 ? 0 : 255 }
    return try #require(context.makeImage())
  }

  private static func file(_ paper: Paper) throws -> Data {
    let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    let line = CGRect(x: 60, y: 390, width: 400, height: 44)
    func sign(_ context: CGContext) {
      write(["Signed by \(name) in spring"], in: "Brush Script MT", 17, from: 404, on: context)
    }
    let picture = try scanned(paper == .scan ? page : line) { context in
      if paper == .scan { write(print, in: "Times New Roman", 11, from: 718, on: context) }
      sign(context)
    }
    return try CoverDesk.drawn([
      { write(["Let to \(name) from May"] + print, in: "Times New Roman", 11, from: 700, on: $0) },
      { context in
        context.draw(picture, in: paper == .scan ? page : line)
        if paper == .scan { context.setTextDrawingMode(.invisible) }
        // The copier has made nothing of the hand.
        write(print + (paper == .scan ? ["S1gn d hy"] : []), in: "Times New Roman", 11, from: 718, on: context)
      },
    ])
  }

  @Test("The last look names the page that a covered name is signed on", arguments: Paper.allCases)
  func signed(_ paper: Paper) async throws {
    let desk = try CoverDesk(Self.file(paper))
    #expect(!ScanWords.shared.isScan(desk.page(1)) && !desk.page(1).isPrint && desk.page(0).isPrint)
    let parts = Self.name.split(separator: " ").map(String.init)
    let area = try await desk.words().filter { parts.contains($0.text) }.reduce(CGRect.null) { $0.union($1.area) }
    try #require(!area.isNull)
    desk.model.blackOut([Cover(area: area.insetBy(dx: -1, dy: -1))], on: desk.page(0).id)
    try await desk.settle()
    let said = try await desk.question(only: nil)
    #expect(said?.contains("can still be read on page 2") == true, "it says: \(said ?? "nothing")")
    await desk.close()
  }
}
