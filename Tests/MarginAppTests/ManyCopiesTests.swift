import CoreText
import Foundation
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// Finder takes all pages of a drag at the same moment, and each of them becomes a copy of its own.
@Suite("Many copies at once")
struct ManyCopiesTests {
  /// Vision reads the words of a copy, and does part of that on the threads that Swift runs tasks on. There is one for
  /// each core. If those who wait for their copies held all of them, none would ever be ready, and nothing else in the
  /// app would go on either, such as saving.
  @Test("More pages than the Mac has cores, with black on each, all arrive when they are dragged out together")
  func dragged() async throws {
    let count = ProcessInfo.processInfo.activeProcessorCount + 2
    let folder = URL.temporaryDirectory.appending(path: "many-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let letter = folder.appending(path: "Letter.pdf")
    try Self.letter(of: count).write(to: letter)
    var packet = Packet(try SourceFile(opening: letter))
    for page in packet.pages {
      try packet.add(.blackout(CGRect(x: 70, y: 600, width: 200, height: 20)), to: page.id)
    }
    let whole = packet
    // If they stood still, no task could say so any more, and the tests would only end when somebody ends them.
    let patience = DispatchWorkItem { fatalError("The copies of a drag stood still for five minutes.") }
    DispatchQueue.global().asyncAfter(deadline: .now() + 300, execute: patience)
    defer { patience.cancel() }
    let written = await withTaskGroup(of: Bool.self) { group in
      for (index, page) in whole.pages.enumerated() {
        let order = PagePromise.Order(
          page: page, number: index + 1, packet: whole, name: .plain("Page \(index + 1)"), reader: PDFKitReader())
        group.addTask {
          if case .written = await PagePromise.write(order, to: folder.appending(path: "Page \(index + 1).pdf")) {
            return true
          }
          return false
        }
      }
      return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
    }
    #expect(written == count)
    for number in 1...count {
      let copy = try #require(PDFDocument(url: folder.appending(path: "Page \(number).pdf")))
      #expect(copy.pageCount == 1 && copy.string?.contains("letter") == true, "page \(number)")
    }
  }

  private static func letter(of pages: Int) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let pdf = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
    for _ in 0..<pages {
      pdf.beginPDFPage(nil)
      pdf.textPosition = CGPoint(x: 72, y: 700)
      let words = NSAttributedString(
        string: "A page of a long letter", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
      CTLineDraw(CTLineCreateWithAttributedString(words), pdf)
      pdf.endPDFPage()
    }
    pdf.closePDF()
    return data as Data
  }
}
