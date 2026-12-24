import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

extension WindowTests {
  @Test("Command-P goes straight to the print panel, with the copy that would be sent")
  func printing() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      desk.model.holdBack([desk.pages[2].id])
      desk.hand.command("p")
      #expect(desk.hand.wait(40) { !desk.hand.printed.isEmpty })
      let copy = try #require(desk.hand.printed.first)
      #expect(copy.report.pages == 2 && copy.report.blackAreas == 1)
      // A line is still to be signed, and that can be done on paper.
      #expect(desk.model.sheet == nil && desk.model.waitingCount == 1)
      #expect(desk.model.sentAt == nil, "printing isn't sending")
    }
  }

  @Test("What the last look finds is shown, and nothing is printed")
  func printingIsStopped() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.add(
        .blackout(CGRect(x: 60, y: 560, width: 80, height: 20), text: "5550104728"),
        to: desk.pages[0].id)
      desk.hand.command("p")
      #expect(
        desk.hand.wait(40) {
          if case .lastLook(.failed) = desk.model.sheet { true } else { false }
        })
      desk.hand.settle(0.4)
      #expect(desk.hand.printed.isEmpty)
    }
  }

  @Test(
    "A name that stands elsewhere is said before it is printed, and can be printed all the same")
  func printingAnyway() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      desk.hand.command("p")
      #expect(desk.hand.wait(40) { desk.model.copyToSend != nil })
      #expect(desk.hand.printed.isEmpty)
      desk.hand.settle(0.5)
      desk.model.printAnyway()
      #expect(desk.hand.printed.count == 1 && desk.model.sheet == nil)
    }
  }

  private static let letter = CGSize(width: 612, height: 792)
  private static let a4 = CGSize(width: 595, height: 842)

  /// Whether macOS puts a page where it says that this paper can be printed on. On a Mac without a printer it doesn't
  /// for the paper that is usual there: the page has the right size and is whole, but lies a little aside.
  private static func isExact(on paper: CGSize) -> Bool {
    !NSPrinter.printerNames.isEmpty || NSPrintInfo().paperSize != paper
  }

  /// Prints into a PDF, with nobody asked and no printer.
  private func printed(_ copy: CheckedCopy, on paper: CGSize, to file: URL) throws -> (
    pages: PDFDocument, onPaper: CGAffineTransform
  ) {
    let settings = NSPrintInfo()
    settings.paperSize = paper
    let operation = try #require(Printing.operation(for: copy, named: copy.hidden.name("Test"), with: settings))
    #expect(operation.jobTitle == "Test")
    operation.showsPrintPanel = false
    operation.showsProgressPanel = false
    operation.printInfo.jobDisposition = .save
    operation.printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = file
    #expect(operation.run())
    // In the middle of what this Mac's printer can reach, and only smaller if it has to be.
    let room = operation.printInfo.imageablePageBounds
    let scale = min(room.width / 612, room.height / 792, 1)
    let place = CGAffineTransform(
      a: scale, b: 0, c: 0, d: scale, tx: room.midX - 306 * scale, ty: room.midY - 396 * scale)
    return (try #require(PDFDocument(url: file)), place)
  }

  @Test("On paper the black is black, pages lie the right way, and nothing is cut off")
  func onPaper() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      var packet = Packet(try SourceFile(opening: files.agreement))
      let black = CGRect(x: 66, y: 104, width: 140, height: 26)
      try packet.add(.blackout(black), to: packet.pages[0].id)
      packet.turn([packet.pages[1].id])
      try packet.takeOut(packet.pages[2].id)
      let copy = try CheckedCopy.make(of: packet.pages, hidden: .now(in: packet))
      let paper = Self.isExact(on: Self.letter) ? Self.letter : Self.a4
      let (printed, place) = try printed(copy, on: paper, to: files.folder.appending(path: "Printed.pdf"))
      #expect(printed.pageCount == 2 && printed.string?.contains("5550104728") == false)

      let first = try #require(printed.page(at: 0))
      let picture = NSBitmapImageRep(
        cgImage: try #require(
          first.thumbnail(of: CGSize(width: paper.width * 2, height: paper.height * 2), for: .mediaBox)
            .cgImage(forProposedRect: nil, context: nil, hints: nil)))
      let scale = CGFloat(picture.pixelsWide) / first.bounds(for: .mediaBox).width
      @MainActor func brightness(_ point: CGPoint) -> CGFloat? {
        let point = point.applying(place)
        return picture.colorAt(x: Int(point.x * scale), y: Int((paper.height - point.y) * scale))?
          .brightnessComponent
      }
      for point in [(70, 108), (136, 117), (202, 126)] {
        #expect(brightness(CGPoint(x: point.0, y: point.1)) ?? 1 < 0.02, "\(point)")
      }
      #expect(brightness(CGPoint(x: 220, y: 117)) ?? 0 > 0.85, "beside it")

      // The page that was turned is turned back by the printer, to fill its paper.
      let second = try #require(printed.page(at: 1))
      let box = second.bounds(for: .mediaBox)
      let words = try #require(second.selection(for: box)).bounds(for: second)
      #expect(
        second.string?.contains("the owner") == true || second.string?.contains("Olive") == true)
      #expect(words.height > 640 * place.a && box.contains(words))
    }
  }

  @Test("On smaller paper a page is made smaller, and on larger paper it keeps its size")
  func paperSizes() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let packet = Packet(try SourceFile(opening: files.statement))
      let copy = try CheckedCopy.make(of: packet.pages, hidden: .now(in: packet))
      for paper in [Self.letter, Self.a4, CGSize(width: 420, height: 595), CGSize(width: 842, height: 1191)] {
        let (pages, place) = try printed(
          copy, on: paper, to: files.folder.appending(path: "\(Int(paper.width)).pdf"))
        let page = try #require(pages.page(at: 0))
        let box = page.bounds(for: .mediaBox)
        #expect(pages.pageCount == 1 && abs(box.width - paper.width) < 1)
        let words = try #require(page.selection(for: box)).bounds(for: page)
        let wanted = CGRect(x: 54, y: 300, width: 504, height: 10).applying(place)
        #expect(abs(words.width - wanted.width) < 3 && box.contains(words))
        if Self.isExact(on: paper) {
          #expect(abs(words.minX - wanted.minX) < 3 && abs(words.maxX - wanted.maxX) < 3)
        } else {
          print(
            "There is no printer: where a page lies on \(paper) was not tested, only its size and that it is whole.")
        }
        #expect(place.a <= 1 && (paper.width < 800 || place.a == 1))
      }
    }
  }
}
