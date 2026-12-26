import CoreText
import DeskKit
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers

@testable import MarginApp
@testable import MarginCore

/// A form that somebody printed and laid into a scanner, or photographed.
enum ScannedForm {
  /// Under the form of the clinic. A page needs a few long lines, or nobody can say how it lies.
  private static let terms = [
    "Please come ten minutes before your first visit and bring this sheet with you.",
    "If you can’t come, tell us the day before, so that somebody else can have your place.",
    "We keep what you write here for as long as your animal is with us, and for a year after that.",
    "Nobody else gets to see it, unless another clinic has to go on with what we began.",
    "You can ask at any time what we have written down, and have it put right.",
  ]

  static func picture(of paper: Data, leaning degrees: CGFloat = 0, withTerms: Bool = false) throws -> CGImage {
    let page = try #require(PDFDocument(data: paper)?.page(at: 0))
    let size = page.bounds(for: .mediaBox).size
    let scale: CGFloat = 200 / 72
    let context = try #require(
      CGContext(
        data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.setFillColor(gray: 0.96, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 4_000, height: 4_000))
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: size.width / 2, y: size.height / 2)
    context.rotate(by: degrees * .pi / 180)
    context.translateBy(x: -size.width / 2, y: -size.height / 2)
    page.draw(with: .mediaBox, to: context)
    context.textMatrix = .identity
    for (row, line) in (withTerms ? terms : []).enumerated() {
      context.textPosition = CGPoint(x: 40, y: 380 - CGFloat(row) * 16)
      let font = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
      let words = NSAttributedString(string: line, attributes: [.init(kCTFontAttributeName as String): font])
      CTLineDraw(CTLineCreateWithAttributedString(words), context)
    }
    return try #require(context.makeImage())
  }

  /// The form as a scanner saves it: a page with a picture on it and nothing else.
  static func file(leaning degrees: CGFloat) throws -> Data {
    let picture = try picture(of: Papers.form(), leaning: degrees, withTerms: true)
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    context.draw(picture, in: box)
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  static func photo(of paper: Data) throws -> Data {
    let data = NSMutableData()
    let to = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(to, try picture(of: paper), nil)
    try #require(CGImageDestinationFinalize(to))
    return data as Data
  }
}

@Suite("Forms that are pictures")
struct ScannedFormTests {
  private static let names = ["Your name", "Phone", "Address", "City", "Postcode"]

  private func packet(leaning degrees: CGFloat) throws -> Packet {
    let scan = try ScannedForm.file(leaning: degrees)
    return Packet(try SourceFile(contents: scan, from: URL(filePath: "/nowhere/Scan.pdf")))
  }

  @Test("A scan that was laid straight is still a form, and nobody looks through it before somebody asks")
  func straightened() async throws {
    var packet = try packet(leaning: 1.6)
    let page = packet.pages[0]
    let finder = FormFinder()
    let crooked = try await finder.read(page, isAsked: true).blanks
    for name in Self.names { #expect(crooked.contains { $0.name == name }, "\(name) in \(crooked.map(\.name))") }

    let straight = try #require(try await PDFKitReader().straightened(page))
    try packet.replace(page.id, with: straight.picture, size: straight.size, movingMarksBy: straight.move)
    let after = packet.pages[0]
    #expect(after.picture != nil)
    #expect(try await finder.read(after, isAsked: false) == FormPage([], isLeftOut: true))
    #expect(finder.timesRead == 1, "that costs a second, and nobody asked")
    let found = try await finder.read(after, isAsked: true).blanks
    for name in Self.names {
      let blank = try #require(found.first { $0.name == name }, "\(name) in \(found.map(\.name))")
      let before = try #require(crooked.first { $0.name == name })
      let place = straight.move(CGPoint(x: before.area.midX, y: before.area.midY))
      #expect(blank.area.insetBy(dx: -3, dy: -3).contains(place), "\(name) went elsewhere: \(blank.area)")
    }
  }

  @Test("A photo of a form that was opened is one too")
  func photo() async throws {
    let page = try Packet([PagePicture(reading: ScannedForm.photo(of: Papers.form()))]).pages[0]
    let found = try await FormFinder().read(page, isAsked: true).blanks
    for name in Self.names { #expect(found.contains { $0.name == name }, "\(name) in \(found.map(\.name))") }
    let first = try #require(found.first { $0.name == "Your name" })
    // Where the same line is on the paper it was taken of.
    let paper = Packet(try SourceFile(contents: Papers.form(), from: URL(filePath: "/nowhere/Form.pdf"))).pages[0]
    let same = try await FormFinder().read(paper, isAsked: true).blanks.first { $0.name == "Your name" }
    let printed = try #require(same)
    #expect(abs(first.area.minY - printed.area.minY) < 2 && abs(first.area.minX - printed.area.minX) < 3)
  }

  @Test("No picture is looked through twice, also after many other pages and after it was turned")
  func once() async throws {
    let finder = FormFinder()
    let picture = try PagePicture(ScannedForm.picture(of: Papers.form()))
    var packet = try Packet([picture])
    let first = try await finder.read(packet.pages[0], isAsked: true)
    #expect(finder.timesRead == 1 && !first.blanks.isEmpty)
    let others = Packet(try SourceFile(contents: Papers.report(12), from: URL(filePath: "/nowhere/Report.pdf"))).pages
    for page in others { _ = try await finder.read(page, isAsked: true) }
    let read = finder.timesRead
    #expect(read > 8)
    #expect(try await finder.read(packet.pages[0], isAsked: true) == first)
    _ = try await finder.blank(at: CGPoint(x: 300, y: 400), on: packet.pages[0])
    packet.turn([packet.pages[0].id])
    #expect(try await finder.read(packet.pages[0], isAsked: true).blanks.count == first.blanks.count)
    #expect(finder.timesRead == read)
  }
}

extension WindowTests {
  /// Seconds for macOS to read a scan. Without a Neural Engine, as on GitHub, it takes most of a minute.
  private static let forReading = 180.0

  @Test("What was filled in before a scan is laid straight isn't asked for again, and Undo brings everything back")
  func answersStayWithTheirBlanks() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "scan-\(UUID().uuidString).pdf")
      try ScannedForm.file(leaning: 1.6).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      try #require(hand.open(file))
      let model = hand.model
      let id = model.packet.pages[0].id
      /// Every blank with what is in it.
      @MainActor func state() -> [String] {
        model.allBlanks.filter { $0.blank.kind != .tick }
          .map { "\($0.blank.name): \(model.answer(in: $0.place)?.answer?.value ?? "-")" }
      }
      @MainActor func isRead() -> Bool { model.lookedThrough.isEmpty && !model.allBlanks.isEmpty }
      model.choose(.fill)
      let start = ContinuousClock.now
      try #require(
        hand.wait(Self.forReading) { isRead() },
        "\(ContinuousClock.now - start), left \(model.lookedThrough.count), \(model.allBlanks.count) blanks, \(String(describing: model.unreadForms))"
      )
      for (name, value) in [("Your name", "Nora Ellis"), ("City", "Port Ellery")] {
        let place = try #require(model.allBlanks.first { $0.blank.name == name }?.place)
        #expect(model.write(value, in: place))
      }
      model.ignore(try #require(model.allBlanks.first { $0.blank.name == "Phone" }?.place))
      let (before, count) = (state(), model.waitingCount)
      #expect(!before.contains { $0.hasPrefix("Phone") })
      #expect(before.contains("Your name: Nora Ellis") && before.contains("City: Port Ellery"))

      model.straighten([id])
      try #require(
        hand.wait(Self.forReading) {
          model.packet.pages[0].hasOriginal && model.readLooks[id] == model.packet.pages[0].look
        })
      try #require(hand.wait(Self.forReading) { isRead() })
      #expect(state() == before, "\(state())")
      #expect(model.waitingCount == count)
      let name = try #require(model.allBlanks.first { $0.blank.name == "Your name" })
      #expect(!model.waits(name.blank, at: name.place))
      // It is the same answer, and typing goes on in it.
      #expect(model.write("Nora M. Ellis", in: name.place) && model.packet.pages[0].marks.count == 2)

      hand.command("z")
      hand.command("z")
      #expect(!model.packet.pages[0].hasOriginal)
      #expect(hand.wait(Self.forReading) { isRead() && state() == before }, "\(state())")
      #expect(model.waitingCount == count)
      hand.command("z", .shift)
      #expect(
        hand.wait(Self.forReading) { model.packet.pages[0].hasOriginal && isRead() && state() == before }, "\(state())")
    }
  }
}
