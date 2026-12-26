import AppKit
import DeskKit
import ImageIO
import MarginCore
import MarginUI
import PDFKit
import Testing
import UniformTypeIdentifiers

@testable import MarginApp

/// Pages that are only pictures, as a scanner makes them.
///
/// They are drawn one after another: macOS never answers when a dozen threads ask for their first font at once.
@MainActor
enum Scans {
  private static let size = CGSize(width: 612, height: 792)

  private static func draw(_ lines: [String], columns: Int = 1, leaning degrees: CGFloat = 0) throws -> CGImage {
    let scale: CGFloat = 2.5
    let context = try #require(
      CGContext(
        data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.setFillColor(gray: 0.97, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 4_000, height: 4_000))
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: size.width / 2, y: size.height / 2)
    context.rotate(by: degrees * .pi / 180)
    context.translateBy(x: -size.width / 2, y: -size.height / 2)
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
  static func file(
    _ pages: [[String]], columns: Int = 1, stamp: String? = nil, leaning degrees: [CGFloat] = []
  ) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    for (index, page) in pages.enumerated() {
      context.beginPDFPage(nil)
      let lean = degrees.indices.contains(index) ? degrees[index] : 0
      context.draw(try draw(page, columns: columns, leaning: lean), in: box)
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
        try pages(await Scans.file([["The rent is 1,250 dollars a month", "Paid by Nora Ellis"]], stamp: stamp)).first)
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
    let page = try #require(try await pages(Scans.file([["Read me once \(UUID().uuidString.prefix(6))"]])).first)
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
    let page = try #require(try await pages(Scans.file([left + right], columns: 2)).first)
    let words = try await PDFKitReader().words(on: page).map(\.text).joined(separator: " ")
    #expect(words == (left + right).joined(separator: " "))
  }

  private static let letter = [
    "The rent is paid on the first day of each month", "and the heating is paid by whoever lives there", "",
    "Whoever moves out says so three months before", "and leaves the rooms the way they were found",
  ]

  @Test("How far a page leans is known to a tenth of a degree", arguments: [0, 0.3, -0.7, 1.2, -3, 8])
  func leaning(degrees: Double) async throws {
    let page = try #require(try await pages(Scans.file([Self.letter], leaning: [degrees])).first)
    _ = try await PDFKitReader().words(on: page)
    let lean = try #require(PDFKitReader().lean(of: page)) * 180 / .pi
    #expect(abs(lean - degrees) < 0.1, "\(lean)")
    let straight = try await PDFKitReader().straightened(page)
    #expect((straight == nil) == (degrees == 0))
    guard let straight else { return }
    #expect(straight.size == page.size)
    var packet = Packet(
      try SourceFile(contents: await Scans.file([Self.letter]), from: URL(filePath: "/nowhere/A.pdf")))
    try packet.replace(packet.pages[0].id, with: straight.picture, size: straight.size, movingMarksBy: straight.move)
    let words = try await PDFKitReader().words(on: packet.pages[0])
    #expect(words.map(\.text).joined(separator: " ") == Self.letter.filter { !$0.isEmpty }.joined(separator: " "))
    #expect(abs(try #require(PDFKitReader().lean(of: packet.pages[0]))) < 0.1 * .pi / 180)
    // A word is where its old place is said to have gone.
    let before = try #require(try await PDFKitReader().words(on: page).first { $0.text == "heating" })
    let after = try #require(words.first { $0.text == "heating" })
    let moved = straight.move(CGPoint(x: before.area.midX, y: before.area.midY))
    #expect(abs(moved.x - after.area.midX) < 3 && abs(moved.y - after.area.midY) < 3)
  }

  @Test("Nothing is cut off at the corners, and a page that has letters itself is left alone")
  func corners() async throws {
    let wide = (0..<31).map { "\($0 + 100) " + String(repeating: "wide lines ", count: 10) + "end" }
    let page = try #require(try await pages(Scans.file([wide], leaning: [4])).first)
    let straight = try #require(try await PDFKitReader().straightened(page))
    let corner = straight.move(CGPoint(x: 612, y: 0))
    #expect(corner.x <= 612.5 && corner.y >= -0.5, "\(corner)")
    let print = try #require(try pages(Papers.statement()).first)
    #expect(try await PDFKitReader().straightened(print) == nil)
  }

  @Test("A number is found in scans under another spelling, and over the end of a line")
  func finding() async throws {
    let all = try await pages(Scans.file([["Call 555 0104 before noon", "or write to us"], ["Phone: 555-0104"]]))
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
      model.messages.endShown(.action)
      #expect(hand.wait { model.packet.pages[3].hasBlackout })
      copy = try Export.data(for: model.packet.pages)
    }
    let page = Packet(try SourceFile(contents: copy, from: URL(filePath: "/nowhere/Copy.pdf"))).pages[1]
    let read = try await PDFKitReader().words(on: page).map(\.text)
    #expect(!read.contains { $0.contains("4471") || $0.contains("2258") }, "\(read)")
    #expect(read.contains("Nora"), "\(read)")
  }

  @Test("A scan that is crooked says so once, and all of them can be laid straight in one step")
  func straightening() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "crooked-\(UUID().uuidString).pdf")
      let lines = (1...5).map { "Line \($0) of a letter that somebody laid down in a hurry" }
      try Scans.file([lines, lines + ["two"], lines + ["three"]], leaning: [1.5, 0, -2]).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      for page in model.packet.pages { model.texts.read(page) }
      // How many there are is only said once all of them were read.
      #expect(hand.wait(60) { model.packet.pages.allSatisfy(model.texts.isRead) })
      #expect(model.crookedFacts.count == 2)
      let pages = model.packet.pages
      let word = try #require(model.texts.words(on: pages[0]).first { $0.text == "letter" })
      model.blackOut([Cover(area: word.area, text: "letter")], on: pages[0].id)
      #expect(hand.press("Straighten"))
      #expect(hand.wait(20) { model.packet.pages[0].hasOriginal && model.isSaid("straightened") })
      #expect(model.message?.detail == "One more page is crooked." && model.packet.pages[0].hasBlackout)
      model.messages.endShown(.action)
      #expect(hand.wait(20) { model.packet.pages[2].hasOriginal })
      #expect(!model.packet.pages[1].hasOriginal)
      hand.settle(0.3)
      hand.command("z")
      hand.command("z")
      #expect(model.packet.pages.allSatisfy { !$0.hasOriginal })
      model.straighten(pages.map(\.id))
      #expect(hand.wait(20) { model.packet.pages.map(\.hasOriginal) == [true, false, true] })
      // Also once the straight pages were read, and wherever somebody looks when they take it back.
      for page in model.packet.pages { model.texts.read(page) }
      #expect(hand.wait(60) { model.packet.pages.allSatisfy(model.texts.isRead) })
      hand.command("z")
      #expect(model.packet.pages.allSatisfy { !$0.hasOriginal }, "one step for all of them")
      #expect(hand.wait(20) { model.crookedFacts.count == 2 })
      model.leaveCrooked(pages[0].id)
      #expect(model.crookedFacts.count == 1)
    }
  }

  /// Pages that can't be laid straight, for one reason or another.
  private struct Stubborn: PageReading {
    let reader = PDFKitReader()
    let why: @Sendable (Page) throws -> Void
    var canStraighten: Bool { true }
    func words(on page: Page) async throws -> [PageWord] { try await reader.words(on: page) }
    func search(for text: String, in pages: [Page]) async throws -> FoundWords {
      try await reader.search(for: text, in: pages)
    }
    func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
    func name(for text: String) -> String { reader.name(for: text) }
    func lean(of page: Page) -> Double? { reader.lean(of: page) }
    func straightened(_ page: Page) async throws -> StraightPage? {
      try why(page)
      return try await reader.straightened(page)
    }
  }

  @Test("A page that can't be laid straight isn't called straight, and it is said why")
  func notStraightened() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "stubborn-\(UUID().uuidString).pdf")
      let lines = (1...5).map { "Line \($0) of a letter that somebody laid down in a hurry" }
      try Scans.file([lines, ["Alone"], lines, lines], leaning: [1.5, 3, 2, 0]).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      var engines = Engines.real(Keeper(WorkInMemory()))
      engines.pages = Stubborn { page in
        if page.source?.index == 2 { throw NotStraightened.notDrawn }
      }
      let hand = Hand(engines: engines)
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      let pages = model.packet.pages.map(\.id)
      @MainActor func said(_ ids: [Page.ID]) -> MarginMessage? {
        model.unsay("straightened")
        model.straighten(ids)
        #expect(
          hand.wait(30) { model.isSaid("straightened") && model.message?.title.hasPrefix("Straightening") == false })
        return model.message
      }
      #expect(hand.wait(20) { model.crooked[pages[0]] != nil })
      let one = said([pages[2]])
      #expect(one?.title == "Page 3 couldn’t be straightened.")
      #expect(one?.detail?.hasPrefix("macOS couldn’t draw it.") == true)
      #expect(one?.kind == .problem)
      #expect(one?.action == "Straighten them", "the first page is crooked too, and can be laid straight all the same")
      let none = said([pages[1]])
      #expect(none?.title == "Page 2 couldn’t be straightened." && none?.detail?.contains("lines of text") == true)
      #expect(said([pages[3]])?.title == "This page is straight already.")
      let all = said(pages)
      #expect(all?.title == "Pages 2 and 3 couldn’t be straightened.", "\(all as Any)")
      #expect(all?.detail?.hasSuffix("The page is straight now.") == true, "\(all as Any)")
      #expect(model.packet.pages.map(\.hasOriginal) == [true, false, false, false])
    }
  }

  @Test("Two versions are compared word by word, and the margin says what stood there before")
  func comparing() async throws {
    try await Desk.onRunLoop {
      let folder = FileManager.default.temporaryDirectory.appending(path: "compare-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      let same = ["The tenant pays the rent every month", "and looks after the garden"]
      let (old, new) = (folder.appending(path: "Draft 1.pdf"), folder.appending(path: "Draft 2.pdf"))
      try Scans.file([same + ["The rent is 900 dollars", "Pets are not allowed here"], ["It ends in June"]]).write(
        to: old)
      try Scans.file([same + ["The rent is 950 dollars"], ["It ends in June", "and may be longer"]]).write(to: new)
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      #expect(hand.open(new))
      let model = hand.model
      model.compare(with: old)
      #expect(hand.wait(20) { model.message?.title == "Three differences." }, "\(model.differences)")
      #expect(model.differences.map(\.before) == ["900", "Pets are not allowed here", ""])
      #expect(model.differences.map(\.after) == ["950", "", "and may be longer"])
      let notes = hand.desk.margin.notes.filter { if case .comment = $0.kind { true } else { false } }
      #expect(notes.map(\.title) == ["Changed", "Taken out", "New"])
      #expect(
        model.packet.pages.allSatisfy { $0.marks.isEmpty } && !model.packet.canUndo, "nothing is put on the pages")
      hand.press(.escape)
      #expect(model.differences.isEmpty && model.message == nil)
      model.compare(with: new)
      #expect(hand.wait(20) { model.message?.title == "Both say the same." })
      // Nor is a copy saved over the version from before.
      let before = try Data(contentsOf: old)
      #expect(throws: Problem.wouldReplaceSource) { try model.packet.save(Data([1]), to: old) }
      #expect(try Data(contentsOf: old) == before)
    }
  }
}
