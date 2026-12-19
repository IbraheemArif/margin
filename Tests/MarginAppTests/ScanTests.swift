import AppKit
import DeskKit
import ImageIO
import MarginCore
import PDFKit
import Testing
import UniformTypeIdentifiers

@testable import MarginApp

/// Pages that are only pictures, as a scanner makes them.
enum Scans {
  private static let size = CGSize(width: 612, height: 792)

  private static func draw(_ lines: [String], columns: Int = 1) throws -> CGImage {
    let scale: CGFloat = 2.5
    let context = try #require(
      CGContext(
        data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.setFillColor(gray: 0.97, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 4_000, height: 4_000))
    context.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    let perColumn = (lines.count + columns - 1) / columns
    for (index, line) in lines.enumerated() {
      let at = CGPoint(x: 72 + CGFloat(index / perColumn) * 250, y: 680 - CGFloat(index % perColumn) * 22)
      (line as NSString).draw(at: at, withAttributes: [.font: NSFont(name: "Times New Roman", size: 13) as Any])
    }
    NSGraphicsContext.restoreGraphicsState()
    return try #require(context.makeImage())
  }

  static func picture(of lines: [String]) throws -> Data {
    let data = NSMutableData()
    let to = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(to, try draw(lines), nil)
    try #require(CGImageDestinationFinalize(to))
    return data as Data
  }

  /// - Parameter stamp: What the program that scanned it wrote under the picture, as real letters.
  static func file(_ pages: [[String]], columns: Int = 1, stamp: String? = nil) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    for page in pages {
      context.beginPDFPage(nil)
      context.draw(try draw(page, columns: columns), in: box)
      if let stamp {
        let line = CTLineCreateWithAttributedString(
          NSAttributedString(string: stamp, attributes: [.font: NSFont.systemFont(ofSize: 8)]))
        context.textPosition = CGPoint(x: 400, y: 20)
        CTLineDraw(line, context)
      }
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }
}

@Suite("Scans")
struct ScanTests {
  private func pages(_ data: Data) throws -> [Page] {
    Packet(try SourceFile(contents: data, from: URL(filePath: "/nowhere/Scan.pdf"))).pages
  }

  @Test("The words of a scan are read where they are, also under the stamp of a program that scans")
  func words() async throws {
    for stamp in [nil, "Scanned with a program"] {
      let page = try #require(
        try pages(Scans.file([["The rent is 1,250 dollars a month", "Paid by Nora Ellis"]], stamp: stamp)).first)
      let words = try await PDFKitReader().words(on: page)
      #expect(words.prefix(7).map(\.text) == ["The", "rent", "is", "1,250", "dollars", "a", "month"], "\(words)")
      let nora = try #require(words.first { $0.text == "Nora" })
      #expect(abs(nora.area.midY - 663) < 5 && (105...135).contains(nora.area.minX), "\(nora.area)")
      #expect(nora.line != words[0].line)
    }
  }

  @Test("A page with a few words of its own isn't taken for a scan, and neither is one under a program's own reading")
  func print() async throws {
    let page = try #require(try pages(Papers.statement()).first)
    #expect(!ScanWords.shared.isScan(page))
    let blank = Packet(try SourceFile.blank(CGSize(width: 612, height: 792))).pages[0]
    #expect(try await PDFKitReader().words(on: blank).isEmpty)
  }

  @Test("A page that several ask for is read once, and whoever stops waiting doesn't stop the others")
  func asking() async throws {
    let page = try #require(try pages(Scans.file([["Read me once \(UUID().uuidString.prefix(6))"]])).first)
    let tasks = (0..<6).map { _ in Task { try await ScanWords.shared.words(on: page) } }
    tasks[1].cancel()
    tasks[4].cancel()
    for (index, task) in tasks.enumerated() where index != 1 && index != 4 {
      #expect(try await task.value.prefix(3).map(\.text) == ["Read", "me", "once"])
    }
    _ = await tasks[1].result
    _ = await tasks[4].result
    #expect(ScanWords.shared.known(page) != nil)
  }

  @Test("Two columns are read one after the other")
  func columns() async throws {
    let left = ["The left column begins", "with these three lines", "and it ends right here"]
    let right = ["The right one follows it", "with three more of them", "which come after the left"]
    let page = try #require(try pages(Scans.file([left + right], columns: 2)).first)
    let words = try await PDFKitReader().words(on: page).map(\.text).joined(separator: " ")
    #expect(words == (left + right).joined(separator: " "))
  }

  @Test("A number is found in scans under another spelling, and over the end of a line")
  func finding() async throws {
    let all = try pages(Scans.file([["Call 555 0104 before noon", "or write to us"], ["Phone: 555-0104"]]))
    let reader = PDFKitReader()
    #expect(try await reader.search(for: "noon or", in: all).unread.count == 2)
    #expect(try await reader.places(sameAs: "555-0104", in: all).map(\.page) == all.map(\.id))
    let found = try await reader.search(for: "noon or", in: all)
    #expect(found.unread.isEmpty && found.places.count == 1 && found.places[0].areas.count == 2)
    #expect(found.places[0].before.hasSuffix("before") && found.places[0].after.hasPrefix("write"))
  }
}

extension WindowTests {
  @Test("Find reads the pages of a scan, words can be copied from it, and what is under black is gone from a copy")
  func scan() async throws {
    var copy = Data()
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "scan-\(UUID().uuidString).pdf")
      let lines = ["Account 4471 0093 2258", "Nora Ellis lives at 14 Alder Lane"]
      try Scans.file([["First page"], lines, ["The last one"], lines, ["And five"]]).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      hand.command("f")
      hand.settle(0.4)
      hand.type("alder")
      #expect(hand.wait(20) { model.foundPlaces.count == 2 })
      #expect(model.foundItems.map(\.page) == [2, 4])
      #expect(hand.wait(20) { model.foundPrinted.unread.isEmpty && model.find.progress == nil })
      #expect(!model.isSaid("unread"))
      hand.command("a")
      hand.type("elephant")
      #expect(
        hand.wait { model.find.result == .nothing && model.isSaid("unread") },
        "\(model.find)")
      hand.press(.escape)

      let page = model.packet.pages[1]
      let text = try #require(model.texts.text(on: page))
      #expect(text.text.contains("Nora Ellis lives at 14 Alder Lane"), "\(text.text)")
      let number = model.texts.words(on: page).prefix(4).map(\.area).reduce(CGRect.null) { $0.union($1) }
      model.blackOut([Cover(area: number, text: "4471 0093 2258")], on: page.id)
      // The same number on the fourth page is offered by itself.
      #expect(hand.wait(20) { model.isSaid(SameElsewhere.id) })
      model.answerMessage()
      #expect(hand.wait { model.packet.pages[3].hasBlackout })
      copy = try Export.data(for: model.packet.pages)
    }
    let page = Packet(try SourceFile(contents: copy, from: URL(filePath: "/nowhere/Copy.pdf"))).pages[1]
    let read = try await PDFKitReader().words(on: page).map(\.text)
    #expect(!read.contains { $0.contains("4471") || $0.contains("2258") }, "\(read)")
    #expect(read.contains("Nora"), "\(read)")
  }
}
