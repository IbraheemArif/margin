import CoreGraphics
import Foundation
import AppKit
import PDFKit
import Testing

@testable import MarginCore

@Suite struct WhiteOutTests {
  private static let area = CGRect(x: 95, y: 395, width: 130, height: 22)

  /// A page of a soft colour that says a number in the middle of it.
  private func packet() throws -> Packet {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 400, height: 600)
    let context = try #require(CGDataConsumer(data: data).flatMap { CGContext(consumer: $0, mediaBox: &box, nil) })
    context.beginPDFPage(nil)
    context.setFillColor(CGColor(srgbRed: 0.9, green: 0.9, blue: 0.88, alpha: 1))
    context.fill(box)
    context.textPosition = CGPoint(x: 100, y: 400)
    let font = CTFontCreateWithName("Helvetica" as CFString, 16, nil)
    CTLineDraw(
      CTLineCreateWithAttributedString(
        NSAttributedString(string: "5550104728", attributes: [.init(kCTFontAttributeName as String): font])), context)
    context.endPDFPage()
    context.closePDF()
    return Packet(try SourceFile(contents: data as Data, from: URL(filePath: "/nowhere/Soft.pdf")))
  }

  @Test("It has the colour of the paper around it, and what was there is gone from the copy")
  func gone() throws {
    var packet = try packet()
    let paper = packet.pages[0].paperColour(around: Self.area)
    #expect(abs(Int(paper.red) - 230) <= 3 && abs(Int(paper.blue) - 224) <= 3, "\(paper)")
    try packet.add(.whiteOut(Self.area, paper: paper), to: packet.pages[0].id)
    #expect(
      packet.pages[0].isPictureInCopy && !Export.isPicturesOnly(packet.pages),
      "under a drawing the words would still be in the file")
    #expect(packet.heldBack.isEmpty && packet.pages[0].blackoutCount == 0)

    let copy = try Export.data(for: packet.pages)
    let page = try #require(PDFDocument(data: copy)?.page(at: 0))
    #expect(page.string?.contains("555") != true && copy.range(of: Data("5550104728".utf8)) == nil)
    let report = try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet)))
    #expect(report.blackAreas == 0 && !report.isPictures)
    // Nothing darker than the paper is left where the number was.
    let picture = page.thumbnail(of: CGSize(width: 800, height: 1200), for: .mediaBox)
    let bitmap = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
    let scale = CGFloat(bitmap.pixelsWide) / 400
    for x in stride(from: Self.area.minX + 3, to: Self.area.maxX - 3, by: 1) {
      for y in stride(from: Self.area.minY + 3, to: Self.area.maxY - 3, by: 1) {
        let colour = bitmap.colorAt(x: Int(x * scale), y: Int((600 - y) * scale))
        #expect((colour?.brightnessComponent ?? 0) > 0.85)
      }
    }
  }

  @Test("An answer that was whited out isn't missed in the copy, and one written on the white is")
  func overAnAnswer() throws {
    func answer(_ text: String, at x: CGFloat) -> Mark {
      Mark(
        .answer(
          Answer(
            text, place: .letters([.init(text, at: CGPoint(x: x, y: 300))], size: 14, angle: 0),
            area: CGRect(x: x, y: 295, width: 120, height: 20))))
    }
    var packet = try packet()
    let id = packet.pages[0].id
    try packet.add(answer("Nora Ellis", at: 100), to: id)
    try packet.add(.whiteOut(CGRect(x: 95, y: 292, width: 130, height: 24), paper: .white), to: id)
    func report(on copy: Data) throws -> CopyReport {
      try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet)))
    }
    let covered = try Export.data(for: packet.pages)
    #expect(try report(on: covered).pages == 1)
    #expect(PDFDocument(data: covered)?.string?.contains("Ellis") != true)
    // Something else is written there now, and has to be in a copy.
    try packet.add(answer("Olive Hart", at: 100), to: id)
    #expect(try report(on: Export.data(for: packet.pages)).pages == 1)
    #expect(throws: CopyMismatch.self) { try report(on: covered) }
  }

  @Test("What is written on it later lies on it, and black lies on everything")
  func order() throws {
    var packet = try packet()
    let id = packet.pages[0].id
    try packet.add(.whiteOut(Self.area, paper: .white), to: id)
    try packet.add(.text("New", at: CGPoint(x: 100, y: 410), on: packet.pages[0]), to: id)
    try packet.add(.blackout(CGRect(x: 10, y: 10, width: 20, height: 20)), to: id)
    try packet.add(.box(CGRect(x: 50, y: 50, width: 40, height: 40)), to: id)
    let layers = packet.pages[0].layers
    #expect(layers[0].isWhiteOut && layers.last?.isBlackout == true && layers.count == 4)
    // It is kept, and a version that doesn't know the colour makes it black and never leaves it out.
    let work = try SavedWork(reading: packet.savedWork.data())
    let again = try Packet(restoring: work, files: packet.sources)
    #expect(again.pages[0].marks == packet.pages[0].marks)
  }
}
