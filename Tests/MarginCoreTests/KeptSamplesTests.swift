import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

/// Work as margin. 0.9.1 and 0.9.2 wrote it, in every version of the format that they could write after the first one.
///
/// The files in `Fixtures/0.9.1` and `Fixtures/0.9.2` never change. If one of these tests fails, somebody's work can't be
/// opened any more: read the old form as well as the new one, and leave the sample as it is. Each new version of the
/// format gets a sample of its own, before the app that writes it is released.
struct KeptSamplesTests {
  /// The versions of margin. whose work is kept here.
  private static let writers = ["0.9.1", "0.9.2"]

  private static func samples(_ writer: String) -> URL {
    URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/\(writer)")
  }

  private static func id(_ number: Int) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-" + String(format: "%012d", number)) ?? UUID()
  }

  private static func work(_ version: Int, by writer: String) throws -> SavedWork {
    try SavedWork(reading: Data(contentsOf: samples(writer).appending(path: "work-\(version).json")))
  }

  /// Opens a sample as the app does, with the paper and the photo it was made on.
  private static func opened(_ version: Int, by writer: String) throws -> Packet {
    let photo = try PagePicture(stored: Data(contentsOf: samples(writer).appending(path: "photo.png")))
    return try Packet(
      restoring: work(version, by: writer), files: [SourceFile(opening: samples(writer).appending(path: "paper.pdf"))],
      pictures: [photo.digest: photo.data])
  }

  // MARK: What is in each

  @Test(arguments: writers) func opensRemarks(_ writer: String) throws {
    #expect(try Self.work(2, by: writer).version == 2)
    let packet = try Self.opened(2, by: writer)
    let (first, second) = (packet.pages[0], packet.pages[1])
    #expect(packet.pages.count == 3 && first.marks.map(\.id) == (1...9).map(Self.id))
    let words = try #require(first.marks[0].highlighted)
    #expect(words.areas == [CGRect(x: 72, y: 696, width: 120, height: 18)] && first.marks[0].remark == "Ask about this")
    #expect(first.marks[1].isPlace && first.marks[1].remark == "Beside nothing")
    #expect(first.marks[2].kind == .box(CGRect(x: 100, y: 500, width: 60, height: 40)))
    #expect(first.marks[2].fill == .white && first.marks[2].isDashed == true && first.marks[2].ink == .blue)
    #expect(first.marks[3].answer?.value == "Nora Ellis" && first.marks[3].answer?.blank == "name")
    #expect(first.marks[4].answer?.place == .tick(CGRect(x: 72, y: 430, width: 14, height: 14)))
    #expect(first.marks[5].typed?.text == "Typed here" && first.marks[5].typed?.followsWords == true)
    #expect(
      first.marks[6].isSignature && first.marks[7].kind == .line(from: CGPoint(x: 10, y: 20), to: CGPoint(x: 90, y: 20))
    )
    let black = try #require(first.marks[8].blackout)
    // 0.9.1 left some words out, so what it read is read anew.
    #expect(black.text == nil && black.reason == "number")
    #expect(Hidden(in: packet).pagesToRead.map(\.id) == [first.id])
    #expect(black.area == CGRect(x: 66, y: 640, width: 340, height: 30))
    // A bookmark.
    #expect(second.marks.count == 1 && second.marks[0].isPlace && second.marks[0].remark == nil)
  }

  @Test(arguments: writers) func opensCroppedPagesAndNewShapes(_ writer: String) throws {
    #expect(try Self.work(3, by: writer).version == 3)
    let packet = try Self.opened(3, by: writer)
    let page = packet.pages[0]
    #expect(page.isTrimmed && page.size == CGSize(width: 500, height: 700))
    #expect(
      page.marks[0..<3].map(\.kind) == [
        .figure(Figure(.star, in: CGRect(x: 50, y: 50, width: 60, height: 60))),
        .figure(Figure(.hexagon, in: CGRect(x: 150, y: 50, width: 60, height: 60))),
        .figure(Figure(.bubble, in: CGRect(x: 250, y: 50, width: 60, height: 60))),
      ])
    let stamp = try #require({ if case .stamp(let stamp) = page.marks[3].kind { stamp } else { nil } }())
    #expect(stamp.text == "PAID" && stamp.hasFrame && stamp.rect == CGRect(x: 100, y: 250, width: 120, height: 40))
    #expect(page.marks[4].isWhiteOut && page.marks[4].cover?.paper == PaperColour(red: 250, green: 248, blue: 240))
    #expect(page.marks[5].blackout?.text == nil && page.cutOff.isEmpty && page.hasBlackout)
    // The second one was straightened, and still has the page it was.
    #expect(packet.pages[1].picture != nil && packet.pages[1].hasOriginal)
  }

  @Test(arguments: writers) func opensWhatIsBlackOnAPartThatWasCutOff(_ writer: String) throws {
    #expect(try Self.work(4, by: writer).version == 4)
    var packet = try Self.opened(4, by: writer)
    let page = packet.pages[0]
    #expect(page.marks.map(\.id) == [Self.id(2)] && page.cutOff.map(\.id) == [Self.id(1), Self.id(3)])
    // They are read on the whole page, and lie there where they did.
    let whole = try #require(Hidden(in: packet).pagesToRead.first)
    #expect(whole.id == page.id && !whole.isTrimmed && page.coveredWords.isEmpty)
    var hidden = Hidden(in: packet)
    hidden.learn([FoundWord("5550104728", in: CGRect(x: 130, y: 698, width: 80, height: 14))], on: page.id)
    #expect(hidden.words.map(\.text) == ["5550104728"])
    packet.uncrop([page.id])
    #expect(packet.pages[0].marks.map(\.id) == (1...3).map(Self.id) && packet.pages[0].cutOff.isEmpty)
    #expect(
      packet.pages[0].marks.compactMap { $0.blackout?.area } == [
        CGRect(x: 66, y: 690, width: 340, height: 30), CGRect(x: 66, y: 740, width: 100, height: 20),
      ])
  }

  @Test(arguments: writers) func opensPageNumbersAndAWatermark(_ writer: String) throws {
    #expect(try Self.work(5, by: writer).version == 5)
    let packet = try Self.opened(5, by: writer)
    let numbers = PageNumbers(
      words: "Page {n} of {total}", numerals: .romanLower, start: 3,
      place: LabelPlace(edge: .top, side: .outside, distance: 30),
      pages: LabelPages(.range, from: 1, to: 9, countsLeftOut: true),
      look: LabelLook(font: "Georgia", size: 9.5, ink: .blue, isBold: true, hasGround: true, matchesPage: true))
    let watermark = Watermark(
      words: "For Olive Hart only", isAcross: false, strength: 0.2, place: LabelPlace(edge: .middle, side: .centre),
      pages: LabelPages(.allButFirst), look: LabelLook(size: 40, ink: .pencil, isBold: false))
    #expect(packet.labels == PageLabels(numbers: numbers, watermark: watermark))
    // The second page is left out, and the fourth one was deleted.
    #expect(packet.pages.count == 2 && packet.pagesInOrder.count == 3 && packet.everyPage.count == 4)
    #expect(packet.pages.map { $0.number?.typed?.text } == ["Page iii of v", "Page v of v"])
    #expect(packet.pages.map { $0.watermark != nil } == [false, true])
  }

  /// Whatever version it was, it is written again the same way, so that an older app can still open it.
  @Test(arguments: 2...5, writers) func writesTheSameAgain(_ version: Int, _ writer: String) throws {
    let written = try Self.opened(version, by: writer).savedWork
    let photo = try Self.photo(writer)
    #expect(written.version == version && written.pictures == (version == 3 ? photo : []))
    #expect(try Self.work(version, by: writer).sources == written.sources)
  }

  private static func photo(_ writer: String) throws -> Set<ContentDigest> {
    [try PagePicture(stored: Data(contentsOf: samples(writer).appending(path: "photo.png"))).digest]
  }
}

extension Mark {
  fileprivate var highlighted: Highlight? { if case .highlight(let words) = kind { words } else { nil } }
  fileprivate var typed: TextNote? { if case .text(let note) = kind { note } else { nil } }
}

extension KeptSamplesTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["WRITE_KEPT_SAMPLES"] != nil))
  func writesTheSamples() throws {
    // Named after the version that writes them, such as 0.9.2.
    let samples = Self.samples(ProcessInfo.processInfo.environment["WRITE_KEPT_SAMPLES"] ?? "")
    let files = FileManager.default
    try files.createDirectory(at: samples, withIntermediateDirectories: true)
    let paper = samples.appending(path: "paper.pdf")
    try RawPDF.pages(["Passport 5550104728", "Nora Ellis", "Nothing here", "Another page"]).data.write(to: paper)
    let photo = try PagePicture(PagesTests.picture(9, 12))
    try photo.data.write(to: samples.appending(path: "photo.png"))
    for version in 2...5 {
      let packet = try Self.packet(version, on: SourceFile(opening: paper), with: photo)
      try packet.savedWork.data().write(to: samples.appending(path: "work-\(version).json"))
    }
  }

  private static func packet(_ version: Int, on file: SourceFile, with photo: PagePicture) throws -> Packet {
    var packet = Packet(file)
    let ids = packet.pages.map(\.id)
    func mark(_ number: Int, _ kind: Mark.Kind, _ change: (inout Mark) -> Void = { _ in }) -> Mark {
      var mark = Mark(kind, id: id(number))
      change(&mark)
      return mark
    }
    let number = Blackout(CGRect(x: 66, y: 690, width: 340, height: 30), text: "Passport 5550104728")
    switch version {
    case 2:
      try packet.takeOut(ids[3])
      let area = CGRect(x: 72, y: 460, width: 200, height: 20)
      let tick = CGRect(x: 72, y: 430, width: 14, height: 14)
      let marks = [
        mark(1, .highlight(Highlight([CGRect(x: 72, y: 696, width: 120, height: 18)]))) {
          $0.remark = "Ask about this"
        },
        mark(2, .place(CGRect(x: 570, y: 300, width: 30, height: 14))) { $0.remark = "Beside nothing" },
        mark(3, .box(CGRect(x: 100, y: 500, width: 60, height: 40))) {
          ($0.fill, $0.isDashed, $0.ink) = (.white, true, .blue)
        },
        mark(
          4,
          .answer(
            Answer(
              "Nora Ellis",
              place: .letters([.init("Nora Ellis", at: CGPoint(x: 74, y: 465))], size: 12, angle: 0), area: area,
              blank: "name", look: PrintLook(font: "Helvetica", isBold: false)))),
        mark(5, .answer(Answer("yes", place: .tick(tick), area: tick))),
        Mark(
          Mark.text("Typed here", at: CGPoint(x: 72, y: 400), on: packet.pages[0]).kind, id: id(6)),
        Mark(Mark.signature(madeUpSignature, on: CGPoint(x: 72, y: 300), height: 30).kind, id: id(7)),
        mark(8, .line(from: CGPoint(x: 10, y: 20), to: CGPoint(x: 90, y: 20))),
        mark(
          9,
          .blackout(
            Blackout(CGRect(x: 66, y: 640, width: 340, height: 30), text: "Passport 5550104728", reason: "number"))),
      ]
      for mark in marks { try packet.add(mark, to: ids[0]) }
      try packet.add(mark(10, .place(CGRect(x: 588, y: 768, width: 16, height: 16))), to: ids[1])
    case 3:
      try packet.crop([ids[0]: CGRect(x: 40, y: 50, width: 500, height: 700)])
      for (number, form) in Figure.Form.allCases.enumerated() {
        let rect = CGRect(x: 50 + CGFloat(number) * 100, y: 50, width: 60, height: 60)
        try packet.add(mark(number + 1, .figure(Figure(form, in: rect))), to: ids[0])
      }
      let stamp = Stamp("PAID", in: CGRect(x: 100, y: 250, width: 120, height: 40), angle: 0.125)
      try packet.add(mark(4, .stamp(stamp)), to: ids[0])
      let paper = PaperColour(red: 250, green: 248, blue: 240)
      try packet.add(
        mark(5, .blackout(Blackout(CGRect(x: 30, y: 400, width: 80, height: 20), paper: paper))), to: ids[0])
      try packet.add(
        mark(6, .blackout(Blackout(CGRect(x: 100, y: 640, width: 120, height: 30), text: "5550104728"))), to: ids[0])
      try packet.replace(ids[1], with: photo, size: CGSize(width: 612, height: 792)) { $0 }
    case 4:
      try packet.add(mark(1, .blackout(number)), to: ids[0])
      try packet.add(mark(2, .box(CGRect(x: 100, y: 300, width: 80, height: 40))), to: ids[0])
      try packet.add(
        mark(3, .blackout(Blackout(CGRect(x: 66, y: 740, width: 100, height: 20), text: "Nora Ellis"))), to: ids[0])
      try packet.crop([ids[0]: CGRect(x: 50, y: 100, width: 400, height: 500)])
    default:
      try packet.takeOut(ids[1])
      try packet.delete(pages: [ids[3]])
      let numbers = PageNumbers(
        words: "Page {n} of {total}", numerals: .romanLower, start: 3,
        place: LabelPlace(edge: .top, side: .outside, distance: 30),
        pages: LabelPages(.range, from: 1, to: 9, countsLeftOut: true),
        look: LabelLook(font: "Georgia", size: 9.5, ink: .blue, isBold: true, hasGround: true, matchesPage: true))
      let watermark = Watermark(
        words: "For Olive Hart only", isAcross: false, strength: 0.2, place: LabelPlace(edge: .middle, side: .centre),
        pages: LabelPages(.allButFirst), look: LabelLook(size: 40, ink: .pencil, isBold: false))
      packet.setLabels(PageLabels(numbers: numbers, watermark: watermark), named: "Add")
    }
    return packet
  }
}
