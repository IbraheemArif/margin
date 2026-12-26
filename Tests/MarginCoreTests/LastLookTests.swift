import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers

@testable import MarginCore

/// The last look at a copy: that it says what is in it, and that it can't be fooled.
struct LastLookTests {
  let folder: TemporaryFolder
  static let secret = CGRect(x: 60, y: 690, width: 200, height: 30)

  init() throws { folder = try TemporaryFolder() }

  private func packet(_ lines: [String] = ["SECRET", "PLAIN", "THIRD"]) throws -> Packet {
    Packet(try folder.open(RawPDF.pages(lines).data, as: "\(lines.joined()).pdf"))
  }

  /// With page 1 blacked out and page 2 signed.
  private func worked() throws -> Packet {
    var packet = try packet()
    try packet.add(.blackout(Self.secret, text: "SECRET"), to: packet.pages[0].id)
    try packet.add(
      .signature(madeUpSignature, on: CGPoint(x: 100, y: 200), height: 40), to: packet.pages[1].id)
    return packet
  }

  private func findings(
    _ copy: Data, _ pages: [Page], isSearchable: Bool = false
  ) -> [CopyMismatch.Finding] {
    do {
      _ = try LastLook.report(
        on: copy, for: LastLook.Request(pages: pages, isSearchable: isSearchable, hidden: .on(pages)))
      return []
    } catch let mismatch as CopyMismatch {
      return mismatch.findings
    } catch {
      Issue.record(error)
      return []
    }
  }

  /// Draws a PDF of its own, to make copies that only look right.
  private func pdf(
    _ pages: [(CGContext) throws -> Void], size: CGSize = CGSize(width: 612, height: 792)
  ) throws
    -> Data
  {
    let data = NSMutableData()
    let consumer = try #require(CGDataConsumer(data: data))
    var box = CGRect(origin: .zero, size: size)
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    for draw in pages {
      context.beginPDFPage(nil)
      try draw(context)
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  /// The picture a page would have if its black areas were forgotten.
  private func uncoveredPicture(_ page: Page, asPhoto: Bool = false) throws -> CGImage {
    let context = try #require(
      CGContext(
        data: nil, width: 1700, height: 2200, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 1700, height: 2200))
    context.scaleBy(x: 1700 / 612, y: 2200 / 792)
    page.drawSheet(in: context)
    page.drawMarks(in: context, except: Set(page.marks.filter(\.isBlackout).map(\.id)))
    let image = try #require(context.makeImage())
    return asPhoto ? try jpeg(image) : image
  }

  private func jpeg(_ image: CGImage) throws -> CGImage {
    let data = NSMutableData()
    let target = try #require(
      CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(target, image, nil)
    try #require(CGImageDestinationFinalize(target))
    let provider = try #require(CGDataProvider(data: data))
    return try #require(
      CGImage(
        jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true,
        intent: .defaultIntent))
  }

  private static let whole = CGRect(x: 0, y: 0, width: 612, height: 792)

  // MARK: What it says

  @Test func saysWhatIsInACopyOfPictures() throws {
    let packet = try worked()
    let copy = try Export.data(for: packet.pages)
    let report = try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet)))
    var expected = CopyReport(pages: 3, bytes: copy.count)
    expected.isPictures = true
    expected.signedPages = [2]
    expected.blackAreas = 1
    expected.details = ["CreationDate", "ModDate", "Producer"]
    #expect(report == expected)
  }

  @Test func saysWhatIsInAnOrdinaryCopy() throws {
    let pdf = RawPDF.page(
      "/MediaBox [0 0 300 400] /CropBox [0 100 300 400]",
      content: """
        BT /F1 18 Tf 20 350 Td (COVERED) Tj ET 0.5 g 0 340 200 40 re f
        0 g BT /F1 18 Tf 20 20 Td (CROPPED) Tj ET BT /F1 18 Tf 20 250 Td (SEEN) Tj ET
        BT 3 Tr /F1 18 Tf 20 200 Td (INVISIBLE) Tj ET
        """)
    let packet = Packet(try folder.open(pdf.data, as: "hidden.pdf"))
    let copy = try Export.data(for: packet.pages)
    let report = try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet)))
    #expect(!report.isPictures && report.searchablePages == [1] && report.signedPages.isEmpty)
    #expect(report.unseenText.map(\.page) == [1])
    let unseen = Set(report.unseenText[0].text.split(separator: " "))
    #expect(unseen == ["COVERED", "CROPPED", "INVISIBLE"])
    #expect(report.pagesWithInvisibleText == [1])
    #expect(report.links == 0 && report.attachments == 0 && report.scripts == 0)
  }

  /// A white box over a part of a line is how people without a better tool hide a name.
  @Test func findsAWordHiddenInTheMiddleOfALine() throws {
    let pdf = RawPDF.page(
      "/MediaBox [0 0 612 792]",
      content: """
        BT /F1 12 Tf 72 700 Td (The tenant Jane Example pays on the first day of each month) Tj ET
        BT /F1 12 Tf 72 680 Td (A line with nothing hidden    and a wide gap) Tj ET
        1 g 131 696 78 14 re f
        """)
    let packet = Packet(try folder.open(pdf.data, as: "name.pdf"))
    let copy = try Export.data(for: packet.pages)
    let report = try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet)))
    #expect(report.unseenText == [.init(page: 1, text: "Jane Example")])
  }

  /// A lease that somebody typed: lines to write on are rows of underscores, points or dashes.
  @Test func linesToWriteOnAreNoHiddenText() throws {
    let pdf = RawPDF.page(
      "/MediaBox [0 0 612 792]",
      content: """
        BT /F1 12 Tf 72 700 Td (Tenant: ______________________ Date: ____________) Tj ET
        BT /F1 12 Tf 72 670 Td (Rent ............................ dollars) Tj ET
        BT /F1 12 Tf 72 640 Td (Signed by __________________ - - - - - - - - - - - -) Tj ET
        BT /F1 12 Tf 72 610 Td (_______________________________________________) Tj ET
        """)
    let packet = Packet(try folder.open(pdf.data, as: "lease.pdf"))
    let copy = try Export.data(for: packet.pages)
    let report = try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet)))
    #expect(report.unseenText.isEmpty, "\(report.unseenText)")
  }

  @Test(arguments: [false, true]) func countsTheBlanksThatAreLeft(_ isBlackedOut: Bool) throws {
    var packet = Packet(
      try folder.open(
        RawPDF.page(
          "/MediaBox [0 0 300 400]",
          content: """
            0.5 w 40 298 m 240 298 l S 40 248 m 240 248 l S 40 198 m 240 198 l S
            40 140 12 12 re S 80 140 12 12 re S BT /F1 10 Tf 40 320 Td (Name) Tj ET
            """
        ).data, as: "form.pdf"))
    let page = packet.firstPage
    let lines = [300, 250, 200].map { CGRect(x: 40, y: $0, width: 200, height: 14) }
    let ticks = [40, 80].map { CGRect(x: $0, y: 140, width: 12, height: 12) }
    let blanks = (lines + ticks).enumerated().map { index, area in
      LastLook.Blank(page: page, area: area, name: "blank \(index)")
    }
    func answer(_ value: String, _ place: Answer.Place, _ area: CGRect) throws {
      try packet.add(Mark(.answer(Answer(value, place: place, area: area))), to: page)
    }
    try answer("1", .letters([.init("1", at: CGPoint(x: 44, y: 302))], size: 9, angle: 0), lines[0])
    try answer("yes", .tick(ticks[1]), ticks[1])
    if isBlackedOut {
      try packet.add(.blackout(lines[2]), to: page)
    }
    let copy = try Export.data(for: packet.pages)
    let report = try LastLook.report(
      on: copy, for: .init(pages: packet.pages, blanks: blanks, hidden: Hidden(in: packet)))
    #expect(
      report.blanksLeft.map(\.name)
        == (isBlackedOut ? ["blank 1", "blank 3"] : ["blank 1", "blank 2", "blank 3"]))
  }

  /// Every kind of page the other tests use, and each is right.
  @Test func hasNothingToObjectToInACopyThatIsRight() throws {
    var packets = [
      try worked(), try packet(), Packet(try folder.open(LeakyPacket.data, as: "l.pdf")),
    ]
    for entries in [
      "/Rotate 90", "/CropBox [140 90 380 420]", "/CropBox [140 90 380 420] /Rotate 270",
    ] {
      let pdf = RawPDF.page(
        "/MediaBox [100 50 400 450] \(entries)",
        content: "1 0 0 rg 180 150 80 60 re f 0 g BT /F1 24 Tf 170 250 Td (Words) Tj ET")
      packets.append(Packet(try folder.open(pdf.data, as: "page\(packets.count).pdf")))
    }
    packets[1].turn([packets[1].firstPage])
    try packets[2].add(
      .signature(madeUpSignature, on: CGPoint(x: 150, y: 60), height: 30), to: packets[2].firstPage)
    try packets[2].insert(PagePicture(PagesTests.picture(400, 300)), at: 1)
    for var packet in packets {
      #expect(try findings(Export.data(for: packet.pages), packet.pages) == [])
      let middle = CGRect(
        x: packet.pages[0].size.width * 0.4, y: packet.pages[0].size.height * 0.4, width: 50,
        height: 30)
      try packet.add(.blackout(middle, text: "covered"), to: packet.firstPage)
      #expect(try findings(Export.data(for: packet.pages), packet.pages) == [])
    }
  }

  // MARK: Copies that look right and aren't

  /// The oldest mistake there is: a black box over words that are still there.
  @Test func findsWordsUnderABlackBox() throws {
    let pages = try worked().pages
    let copy = try pdf(
      pages.map { page in
        { context in
          page.draw(in: context)
        }
      })
    let found = findings(copy, pages)
    #expect(found.contains(.heldText("SECRET", page: 1)))
    #expect(found.contains(.notPictures(page: 1)) && found.contains(.textAtBlack(page: 1)))
    #expect(found.contains(.unexpectedText(page: 1)))
  }

  /// The same mistake with a picture: it was made before the black, which only lies on top.
  @Test(arguments: [false, true]) func findsAPictureThatIsOnlyCovered(_ asPhoto: Bool) throws {
    let pages = try worked().pages
    let copy = try pdf(
      pages.map { page in
        let picture = try uncoveredPicture(page, asPhoto: asPhoto)
        return { context in
          context.draw(picture, in: Self.whole)
          if page.hasBlackout {
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(Self.secret)
          }
        }
      })
    let found = findings(copy, pages)
    #expect(found == [asPhoto ? .onlyCovered(page: 1) : .notPictures(page: 1)])
  }

  @Test func findsAnAreaThatIsNotBlack() throws {
    let pages = try worked().pages
    let pictures = try pages.map { try uncoveredPicture($0) }
    let copy = try pdf(
      pictures.map { picture in { $0.draw(picture, in: Self.whole) } })
    #expect(findings(copy, pages).contains(.notBlack(page: 1)))
  }

  /// Made by the app itself, for marks that are not quite the ones that were asked for.
  @Test(arguments: [
    CGRect(x: 61, y: 690, width: 200, height: 30), CGRect(x: 60, y: 689, width: 200, height: 30),
    CGRect(x: 60, y: 690, width: 199, height: 30), CGRect(x: 60, y: 690, width: 200, height: 29),
  ])
  func findsAnAreaThatIsOffByOnePoint(_ area: CGRect) throws {
    let pages = try worked().pages
    var other = try packet()
    try other.add(.blackout(area), to: other.pages[0].id)
    try other.add(
      .signature(madeUpSignature, on: CGPoint(x: 100, y: 200), height: 40), to: other.pages[1].id)
    #expect(try findings(Export.data(for: other.pages), pages) == [.notBlack(page: 1)])
  }

  @Test func findsASecondPictureBehindTheFirst() throws {
    let pages = try worked().pages
    let honest = try #require(CGDataProvider(data: Export.data(for: pages) as CFData))
    let document = try #require(CGPDFDocument(honest))
    let uncovered = try uncoveredPicture(pages[0])
    let copy = try pdf(
      (1...3).map { number in
        { context in
          if number == 1 { context.draw(uncovered, in: Self.whole) }
          context.drawPDFPage(try #require(document.page(at: number)))
        }
      })
    #expect(findings(copy, pages).contains(.notPictures(page: 1)))
  }

  /// Shapes keep their exact form in a file, so lines from the original don't belong on a picture,
  /// even if nobody would notice them.
  @Test func findsALineDrawnOverAPicture() throws {
    let pages = try worked().pages
    let pictures = try pages.enumerated().map { index, page in
      try PrintedPage(page, number: index + 1).image
    }
    let copy = try pdf(
      pictures.map { picture in
        { context in
          context.draw(picture, in: Self.whole)
          context.addLines(between: [CGPoint(x: 9, y: 9), CGPoint(x: 9, y: 9.1)])
          context.strokePath()
        }
      })
    #expect(findings(copy, pages) == (1...3).map { .notPictures(page: $0) })
  }

  /// Text that nobody sees but everybody can select, as scanners and readers add it, whichever way it runs.
  @Test(
    arguments: [
      (CGPoint(x: 100, y: 300), "SECRET"), (CGPoint(x: 80, y: 700), "SECRET"),
      (CGPoint(x: 100, y: 300), "other"), (CGPoint(x: 80, y: 700), "other"),
    ], 0..<4)
  func findsInvisibleWords(_ text: (place: CGPoint, word: String), _ turned: Int) throws {
    let (place, word) = text
    let pages = try worked().pages
    // Put there by something else than the export, which would have left it out.
    let isOnBlack = Self.secret.intersects(
      CGRect(origin: place, size: CGSize(width: 60, height: 12)))
    let copy = try pictureCopy(pages, word: word, at: place, QuarterTurn(turned))
    let found = findings(copy, pages, isSearchable: true)
    #expect(found.contains(.heldText("SECRET", page: 1)) == (word == "SECRET"))
    #expect(found.contains(.textAtBlack(page: 1)) == isOnBlack)
    // Where there is nothing to see, there is nothing to find either.
    #expect(found.contains(.unexpectedText(page: 1)))
    #expect(findings(copy, pages).contains(.unexpectedText(page: 1)))
  }

  /// A space or a last letter that is written by itself goes on where its word ends. Whatever else lies over nothing but
  /// paper stops the copy, however narrow it is and however near to a word.
  @Test(arguments: [
    ([" "], 0, true), (["I"], 4, false), (["1"], 3, false), (["1"], -40, false), (["other"], 0, false),
    (["I", "I", "I", "I"], 0, false), ([" ", "other"], 0, false),
  ])
  func findsWhatGoesOnFromNoWord(_ next: [String], after gap: CGFloat, isFine: Bool) throws {
    func line(_ text: String) -> (CTLine, width: CGFloat) {
      let line = CTLineCreateWithAttributedString(Lettering.attributed(text, size: 12, colour: nil))
      return (line, CTLineGetTypographicBounds(line, nil, nil, nil))
    }
    let (word, width) = line("Nora")
    let ink = RawPDF.page("/MediaBox [0 0 612 792]", content: "100 500 \(width - 1) 12 re f")
    var packet = Packet(try folder.open(ink.data, as: "beside.pdf"))
    // Only a page with something black on it is a picture in its copy.
    try packet.add(.blackout(Self.secret, text: "SECRET"), to: packet.firstPage)
    let pages = packet.pages
    let printed = try PrintedPage(pages[0], number: 1)
    let copy = try pdf([
      { context in
        context.draw(printed.image, in: Self.whole)
        context.setTextDrawingMode(.invisible)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: 100, y: 502)
        CTLineDraw(word, context)
        var end = 100 + width + gap
        for (text, width) in next.map(line) {
          context.textPosition = CGPoint(x: end, y: 502)
          CTLineDraw(text, context)
          end += width
        }
      }
    ])
    #expect(findings(copy, pages, isSearchable: true) == (isFine ? [] : [.unexpectedText(page: 1)]))
  }

  /// Where a word is in relation to the black, on a page that is read from left to right.
  enum Covered: CaseIterable {
    /// The last of its letters, or the first.
    case end, beginning
    /// The lower or the upper part of all of them.
    case bottom, top
    /// The black was meant for it and lies beside it, behind it or under it.
    case besideIt, underIt
    /// Nothing. The black lies on another one.
    case no

    /// The word is written from 100 to 149 and reaches from 498 to 510.
    var black: CGRect {
      switch self {
      case .end: CGRect(x: 143, y: 496, width: 60, height: 16)
      case .beginning: CGRect(x: 60, y: 496, width: 46, height: 16)
      case .bottom: CGRect(x: 90, y: 480, width: 70, height: 22)
      case .top: CGRect(x: 90, y: 505, width: 70, height: 22)
      case .besideIt: CGRect(x: 151, y: 496, width: 60, height: 16)
      case .underIt: CGRect(x: 90, y: 470, width: 70, height: 22)
      case .no: CGRect(x: 90, y: 296, width: 70, height: 16)
      }
    }
  }

  /// A word that can be read although it was blacked out is found whichever way the page lies, as print and as a scan. What
  /// is left out above and below the letters, because lines are close, is left out nowhere else.
  @Test(arguments: Covered.allCases, 0..<4)
  func findsAWordBesideTheBlack(_ covered: Covered, _ turned: Int) throws {
    let turn = QuarterTurn(turned)
    let way = turn.transform(on: Self.whole.size)
    for isScan in [false, true] {
      let print = RawPDF.page(
        "/MediaBox [0 0 612 792]", content: "BT /F1 12 Tf 100 500 Td (SECRET) Tj 0 -200 Td (SECRET) Tj ET"
      ).data
      let file = try isScan ? scan(of: print) : print
      var packet = Packet(try folder.open(file, as: "\(covered)-\(turned)-\(isScan).pdf"))
      packet.turn([packet.pages[0].id], by: turn)
      let id = packet.pages[0].id
      try packet.add(.blackout(covered.black.applying(way), text: "SECRET"), to: id)
      let pages = packet.pages
      let printed = try PrintedPage(pages[0], number: 1)
      #expect(printed.isLossy == isScan)
      // Put there by something else than the export, which writes no word that touches the black.
      let copy = try pdf(
        [
          { context in
            context.draw(printed.image, in: CGRect(origin: .zero, size: printed.size))
            if printed.isLossy { printed.black.forEach { context.fill($0) } }
            context.setTextDrawingMode(.invisible)
            context.concatenate(way)
            let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
            context.textMatrix = .identity
            let word = CFAttributedStringCreate(nil, "SECRET" as CFString, [kCTFontAttributeName: font] as CFDictionary)
            context.textPosition = CGPoint(x: 100, y: 500)
            CTLineDraw(CTLineCreateWithAttributedString(try #require(word)), context)
          }
        ], size: printed.size)
      let areas = [500, 300].map { CGRect(x: 100, y: $0 - 2.4, width: 48.7, height: 12).applying(way) }
      let places = areas.map { LastLook.Place(page: id, areas: [$0], text: "SECRET", said: "SECRET") }
      // Whoever looked on the page found the word there, or it is all that anybody knows.
      for known in covered == .no ? [[], places] : [[], [places[0]]] {
        let isMissed = !known.isEmpty && (covered == .besideIt || covered == .underIt)
        let isTouched = ![.besideIt, .underIt, .no].contains(covered)
        let request = LastLook.Request(pages: pages, isSearchable: true, hidden: .on(pages, knowing: known))
        var found: [CopyMismatch.Finding] = []
        do {
          _ = try LastLook.report(on: copy, for: request)
        } catch let mismatch as CopyMismatch {
          found = mismatch.findings
        }
        #expect(
          found.contains(.heldText("SECRET", page: 1)) == (isTouched || isMissed),
          "\(covered), turned \(turned), \(isScan ? "scan" : "print"), \(known.count) known: \(found)")
        #expect(found.contains(.textAtBlack(page: 1)) == isTouched)
      }
    }
  }

  /// The page as a grainy picture, as a scanner makes it.
  private func scan(of file: Data) throws -> Data {
    let page = try #require(PDFDocument(data: file)?.page(at: 0))
    let context = try #require(
      CGContext(
        data: nil, width: 1700, height: 2200, bitsPerComponent: 8, bytesPerRow: 1700,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 1700, height: 2200))
    context.scaleBy(x: 1700 / 612, y: 2200 / 792)
    page.draw(with: .mediaBox, to: context)
    context.flush()
    let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    var random = SeededRandom(seed: 7)
    for index in 0..<1700 * 2200 { pixels[index] -= min(pixels[index], .random(in: 0...15, using: &random)) }
    let image = try #require(context.makeImage())
    return try pdf([{ $0.draw(image, in: Self.whole) }])
  }

  private func pictureCopy(
    _ pages: [Page], word: String, at place: CGPoint, _ turn: QuarterTurn = .none
  ) throws -> Data {
    let printed = try pages.enumerated().map { try PrintedPage($0.element, number: $0.offset + 1) }
    return try pdf(
      printed.enumerated().map { index, page in
        { context in
          context.draw(page.image, in: Self.whole)
          guard index == 0 else { return }
          context.setTextDrawingMode(.invisible)
          context.textMatrix = turn.aboutOrigin
          context.textPosition = place
          CTLineDraw(
            CTLineCreateWithAttributedString(
              Lettering.attributed(word, size: 12, colour: nil)), context)
        }
      })
  }

  @Test func findsPagesInTheWrongPlace() throws {
    let packet = try worked()
    let pages = packet.pages
    var swapped = packet
    swapped.move(pages[2].id, to: 0)
    let copy = try Export.data(for: swapped.pages)
    #expect(findings(copy, pages).contains(.notBlack(page: 1)))
    #expect(findings(copy, pages).contains(.signatureMissing(page: 2)))

    // Two ordinary pages of print that only say different things.
    func lines(_ seed: UInt64) -> RawPDF {
      var random = SeededRandom(seed: seed)
      let content = (0..<40).map { line in
        let words = (0..<9).map { _ in
          String(repeating: "n", count: .random(in: 1...9, using: &random))
        }.joined(separator: " ")
        return "BT /F1 11 Tf 60 \(720 - line * 16) Td (\(words)) Tj ET"
      }.joined(separator: " ")
      return RawPDF.page("/MediaBox [0 0 612 792]", content: content)
    }
    var two = Packet(try folder.open(lines(1).data, as: "one.pdf"))
    try two.append(folder.open(lines(2).data, as: "two.pdf"))
    let wanted = two.pages
    two.move(wanted[0].id, to: 1)
    #expect(
      try findings(Export.data(for: two.pages), wanted) == [.wrongPage(1), .wrongPage(2)])
  }

  @Test func findsAMissingAndAnEmptyPage() throws {
    let pages = try packet().pages
    #expect(
      try findings(Export.data(for: Array(pages.dropLast())), pages)
        == [.pageCount(2, expected: 3)])
    let empty = try pdf([{ pages[0].draw(in: $0) }, { _ in }, { pages[2].draw(in: $0) }])
    #expect(findings(empty, pages).contains(.wrongPage(2)))
    let small = try pdf(
      pages.map { page in { page.draw(in: $0) } }, size: CGSize(width: 600, height: 792))
    #expect(
      findings(small, pages) == [.wrongSize(page: 1), .wrongSize(page: 2), .wrongSize(page: 3)])
    #expect(findings(Data("%PDF-1.7".utf8), pages) == [.unreadable])
    #expect(try findings(Export.data(for: pages).prefix(900), pages) != [])
  }

  @Test func findsAMissingSignatureAndAnswer() throws {
    var packet = try packet()
    let bare = packet.pages
    let name = Mark.signature(madeUpSignature, on: CGPoint(x: 100, y: 200), height: 40)
    try packet.add(name, to: bare[1].id)
    let area = CGRect(x: 100, y: 400, width: 100, height: 20)
    let place = Answer.Place.letters(
      [.init("Yes", at: CGPoint(x: 102, y: 404))], size: 12, angle: 0)
    let answer = Mark(.answer(Answer("Yes", place: place, area: area)))
    try packet.add(answer, to: bare[2].id)
    let asked = packet.pages
    let missing: [CopyMismatch.Finding] = [.signatureMissing(page: 2), .answerMissing(page: 3)]
    // On these nearly empty pages, the page as a whole looks wrong too.
    #expect(try findings(Export.data(for: bare), asked).filter { $0 != .wrongPage(2) } == missing)
    // In the wrong place, or in pencil, it isn't the one that was asked for.
    try packet.move(mark: name.id, by: CGSize(width: 0, height: 80))
    try packet.restyle(mark: answer.id, ink: .yellow)
    #expect(
      try findings(Export.data(for: packet.pages), asked).filter { $0 != .wrongPage(2) } == missing)
  }

  /// Real signatures are thin, small, on a scan, or have something drawn over them.
  @Test(arguments: [false, true], [false, true])
  func seesASignatureThatIsHardToSee(_ isScan: Bool, _ isBlackedOut: Bool) throws {
    var random = SeededRandom(seed: 8)
    let grain = (0..<150 * 200).map { _ in
      String(format: "%02x", Int.random(in: 215...250, using: &random))
    }.joined()
    let pdf = RawPDF.page(
      "/MediaBox [0 0 300 400]", content: isScan ? "q 300 0 0 400 0 0 cm /Scan Do Q" : "",
      resources: "/XObject << /Scan 6 0 R >>",
      extra: [
        RawPDF.stream(
          grain + ">",
          "/Type /XObject /Subtype /Image /Width 150 /Height 200 /BitsPerComponent 8 /ColorSpace /DeviceGray /Filter /ASCIIHexDecode"
        )
      ])
    let line = (0...60).map { step in
      Signature.Point(x: Double(step) * 3, y: 30 * sin(Double(step) / 5), width: 0.8)
    }
    let thin = try #require(Signature([line]))
    for (name, height, over) in [
      (thin, 60, false), (thin, 14, false), (madeUpSignature, 10, false),
      (madeUpSignature, 30, true),
    ] as [(Signature, CGFloat, Bool)] {
      var packet = Packet(try folder.open(pdf.data, as: "scan.pdf"))
      let id = packet.firstPage
      try packet.add(.signature(name, on: CGPoint(x: 60, y: 100), height: height), to: id)
      if over {
        try packet.add(
          .highlighter([CGPoint(x: 50, y: 110), CGPoint(x: 200, y: 110)], width: 40), to: id)
        try packet.add(.pen([CGPoint(x: 50, y: 95), CGPoint(x: 200, y: 125)]), to: id)
      }
      if isBlackedOut {
        try packet.add(.blackout(CGRect(x: 20, y: 300, width: 90, height: 20)), to: id)
      }
      let copy = try Export.data(for: packet.pages)
      let report = try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet)))
      #expect(report.signedPages == [1], "\(height) high")
    }
  }

  /// Signing where the page is cropped off would send an unsigned page.
  @Test func findsASignatureOthersCannotSee() throws {
    let pdf = RawPDF.page("/MediaBox [0 0 300 400] /CropBox [0 200 300 400]")
    var packet = Packet(try folder.open(pdf.data, as: "crop.pdf"))
    try packet.add(
      .signature(madeUpSignature, on: CGPoint(x: 100, y: 60), height: 40), to: packet.firstPage)
    #expect(
      try findings(Export.data(for: packet.pages), packet.pages) == [.signatureMissing(page: 1)])
  }

  // MARK: Things that come along

  /// Adds objects to a copy as part of the only version in it. `entries` go into its catalogue.
  private func adding(_ objects: [String], catalogue entries: String = "", to copy: Data) throws
    -> Data
  {
    var bytes = copy
    let root = Data("<< /Type /Catalog".utf8)
    let table = try #require(bytes.range(of: Data("xref\n".utf8)))
    var new = ""
    for (index, object) in objects.enumerated() {
      new += "\(900 + index) 0 obj\n\(object)\nendobj\n"
    }
    bytes.insert(contentsOf: Data(new.utf8), at: table.lowerBound)
    let catalogue = try #require(bytes.range(of: root))
    // Longer than before, which moves everything behind it. Readers find the objects by looking.
    bytes.replaceSubrange(catalogue, with: root + Data(" \(entries)".utf8))
    return bytes
  }

  @Test(arguments: [
    (
      ["<< /Type /Annot /Subtype /Link /Rect [0 0 9 9] /A << /S /URI /URI (x) >> >>"],
      "/Extra [900 0 R]", CopyMismatch.Finding.links(2)
    ),
    (
      ["<< /Type /Filespec /F (a) /EF << /F 901 0 R >> >>", "<< >>"], "/AF [900 0 R]",
      .attachments(2)
    ),
    (["<< /S /JavaScript /JS (app) >>"], "/OpenAction 900 0 R", .scripts(2)),
    (["<< /S /#4aavaScript /J#53 (app) >>"], "/Names << /JavaScript 900 0 R >>", .scripts(2)),
    (["<< /Type /Outlines >>"], "/Outlines 900 0 R", .bookmarks),
    (["<< /Fields [] >>"], "/AcroForm 900 0 R", .annotations),
    (["<< /Type /Metadata /Length 0 >>"], "/Metadata 900 0 R", .details),
    (["<< /Title (Lease) /Producer (x) >>"], "/Extra 900 0 R", .details),
    (["(a lost string)"], "", .leftovers),
  ])
  func findsWhatDoesNotBelongInACopy(
    _ objects: [String], _ entries: String, _ finding: CopyMismatch.Finding
  ) throws {
    for packet in [try worked(), try packet()] {
      let copy = try Export.data(for: packet.pages)
      let file = CopyFile(try adding(objects, catalogue: entries, to: copy))
      #expect(CopyFile(copy).leftovers.isEmpty && !CopyFile(copy).hasLaterVersion)
      #expect(file.objects.count == CopyFile(copy).objects.count + objects.count)
      let found = try findings(adding(objects, catalogue: entries, to: copy), packet.pages)
      #expect(found.contains(finding), "\(found)")
    }
  }

  /// macOS stores a picture once, however many pages look like that. Two blank pages are enough.
  @Test(arguments: [["SECRET", "", "", "PLAIN"], ["SECRET", "SAME", "SAME", "SAME"]])
  func knowsPagesThatLookTheSame(_ lines: [String]) throws {
    var packet = try packet(lines)
    try packet.add(.blackout(Self.secret, text: "SECRET"), to: packet.firstPage)
    let copy = try Export.data(for: packet.pages)
    #expect(CopyFile(copy).objects.count(where: \.isPicture) < lines.count)
    #expect(findings(copy, packet.pages) == [])
    // One that belongs to no page, although there are no more pictures than pages now.
    let picture =
      "<< /Type /XObject /Subtype /Image /Width 1 /Height 1 /BitsPerComponent 8 /ColorSpace /DeviceGray /Length 1 >>\nstream\n0\nendstream"
    #expect(try findings(adding([picture], catalogue: "/Extra 900 0 R", to: copy), packet.pages) == [.leftovers])
  }

  @Test func findsALinkAddedWithPDFKit() throws {
    let packet = try packet()
    let document = try #require(PDFDocument(data: Export.data(for: packet.pages)))
    let link = PDFAnnotation(
      bounds: CGRect(x: 9, y: 9, width: 50, height: 9), forType: .link, withProperties: nil)
    link.url = URL(string: "https://example.com")
    document.page(at: 1)?.addAnnotation(link)
    document.documentAttributes?[PDFDocumentAttribute.titleAttribute] = "Lease"
    let found = findings(try #require(document.dataRepresentation()), packet.pages)
    #expect(found.contains { if case .links = $0 { true } else { false } })
    #expect(found.contains(.annotations) && found.contains(.details))
  }

  @Test func findsAnEarlierVersionAndWhatFollowsTheEnd() throws {
    let packet = try worked()
    let copy = try Export.data(for: packet.pages)
    let later =
      copy + Data("\n7 0 obj\n<< >>\nendobj\ntrailer\n<< /Prev 5 >>\nstartxref\n5\n%%EOF\n".utf8)
    #expect(findings(later, packet.pages).contains(.otherVersion))
    #expect(findings(copy + Data("something".utf8), packet.pages).contains(.otherVersion))
    #expect(findings(copy + Data("\n\n".utf8), packet.pages).isEmpty)
  }

  /// The secret as bytes: plain, as a PDF writes other scripts, and inside a compressed part.
  @Test func findsHeldTextAnywhereInTheBytes() throws {
    let number = "ID 4417-99"
    var packet = try packet()
    try packet.add(.blackout(Self.secret, text: number), to: packet.firstPage)
    let copy = try Export.data(for: packet.pages)
    let packed =
      try (Data("about \(number) things".utf8) as NSData).compressed(using: .zlib) as Data
    var stream = Data("<< /Length \(packed.count + 2) /Filter /FlateDecode >>\nstream\n".utf8)
    stream += [0x78, 0x9C] + packed + Data("\nendstream".utf8)
    let digits = number.utf8.map { String($0, radix: 16) }.joined()
    let wide = Data("(".utf8) + (number.data(using: .utf16BigEndian) ?? Data()) + Data(")".utf8)
    for hidden in [Data("(\(number))".utf8), Data("<\(digits)>".utf8), wide, stream] {
      var bytes = copy
      let table = try #require(bytes.range(of: Data("xref\n".utf8)))
      bytes.insert(
        contentsOf: Data("900 0 obj\n".utf8) + hidden + Data("\nendobj\n".utf8),
        at: table.lowerBound)
      let found = findings(bytes, packet.pages)
      #expect(found.contains(.heldText(number, page: nil)) && found.contains(.leftovers))
    }
  }

  /// Words that every PDF has in it, as a part of how it is written.
  @Test(arguments: ["Page", "Font", "Version", "Image", "Producer", "macOS", "Width", "obj", "R"])
  func isNotFooledByItsOwnLanguage(_ word: String) throws {
    var packet = try packet()
    try packet.add(.blackout(Self.secret, text: word), to: packet.firstPage)
    #expect(try findings(Export.data(for: packet.pages), packet.pages) == [])
  }

  /// Pages whose sides aren't whole numbers of pixels, with black in the far corners.
  @Test(arguments: [
    CGSize(width: 611.28, height: 791.52), CGSize(width: 841.89, height: 595.28),
    CGSize(width: 37.3, height: 50.7), CGSize(width: 1190.55, height: 1683.78),
  ])
  func findsBlackInTheCornersOfOddPages(_ size: CGSize) throws {
    let pdf = RawPDF.page(
      "/MediaBox [0 0 \(size.width) \(size.height)]", content: "0.9 0.5 0.5 rg 0 0 9999 9999 re f")
    var packet = Packet(try folder.open(pdf.data, as: "odd.pdf"))
    for corner in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)] {
      let area = CGRect(
        x: (size.width - 9.3) * corner.0, y: (size.height - 7.7) * corner.1, width: 9.3, height: 7.7
      )
      try packet.add(.blackout(area), to: packet.firstPage)
    }
    // As thin as a hair.
    try packet.add(
      .blackout(CGRect(x: 12, y: 20.3, width: 10, height: 0.05)), to: packet.firstPage)
    #expect(try findings(Export.data(for: packet.pages), packet.pages) == [])
  }

  @Test func saysWhatWasWrong() throws {
    func said(_ text: String, on page: Int?, black: Int? = 1, isName: Bool = false) -> String {
      CopyMismatch([.heldText(text, page: page), .links(1)], held: [text: .init(page: black, isName: isName)])
        .localizedDescription
    }
    #expect(
      said("555-0104", on: 2)
        == "A number you blacked out on page 1 can still be read on page 2. 1 more thing was wrong. Black it out there too, or leave that page out."
    )
    #expect(
      said("Nora Ellis", on: 2, isName: true).hasPrefix("A name you blacked out on page 1 can still be read on page 2.")
    )
    #expect(said("the cat", on: 1).hasPrefix("Something you blacked out on page 1 can still be read on the same page."))
    #expect(
      said("the cat", on: 4, black: nil).hasPrefix(
        "Something you blacked out on another page can still be read on page 4."))
    #expect(
      CopyMismatch([.notBlack(page: 1)]).localizedDescription
        == "Something you blacked out on page 1 isn’t solid black. Leave that page out, and the others can go."
    )
  }

  /// People send a picture of such a message to whoever may help, and it must not say what they blacked out.
  @Test func neverSaysWhatIsBlackedOut() throws {
    let pages: [Int?] = [nil, 1, 4]
    for (secret, page) in ["Nora Ellis", "5550104728", "14 Alder Lane"].flatMap({ text in pages.map { (text, $0) } }) {
      let said = CopyMismatch([.heldText(secret, page: page)], held: [secret: .init(page: 1, isName: true)])
        .localizedDescription
      #expect(!said.contains("Ellis") && !said.contains("555") && !said.contains("Alder"))
    }
    // A mistake of the app is reported where not everybody reads it.
    let mistake = CopyMismatch([.heldText("Nora Ellis", page: nil)]).localizedDescription
    #expect(mistake.contains("in private") && mistake.hasSuffix("Don’t send the document or a picture of it."))
  }

  @Test func callsThePagesByTheirNumbersInTheDocument() {
    let mismatch = CopyMismatch(
      [.heldText("555-0104", page: 1), .wrongPage(2), .heldText("x", page: nil)],
      held: ["555-0104": .init(page: 2, isName: false)])
    #expect(mismatch.counted(as: [4, 7]).page == 4)
    #expect(
      mismatch.counted(as: [4, 7]).localizedDescription.hasPrefix(
        "A number you blacked out on page 7 can still be read on page 4."))
    #expect(
      mismatch.counted(as: [4, 7]).findings
        == [.heldText("555-0104", page: 4), .wrongPage(7), .heldText("x", page: nil)])
    #expect(Problem.pageFailed(2).counted(as: [4, 7]) == .pageFailed(7))
    #expect(Problem.tooLargeToBlackOut(1).counted(as: [4, 7]) == .tooLargeToBlackOut(4))
    #expect(Problem.locked.counted(as: [4, 7]) == .locked)
    var report = CopyReport(pages: 2, bytes: 1)
    (report.signedPages, report.searchablePages) = ([2], [1, 2])
    report.alsoWritten = [.init(page: 1, text: "Nora")]
    let counted = report.counted(as: [4, 7])
    #expect(counted.signedPages == [7] && counted.searchablePages == [4, 7])
    #expect(counted.alsoWritten.map(\.page) == [4] && counted.pages == 2)
  }

  @Test func canBeCancelled() async throws {
    let packet = try packet((1...30).map { "P\($0)" })
    let copy = try Export.data(for: packet.pages)
    let pages = packet.pages
    let task = Task.detached {
      var count = 0
      do {
        _ = try LastLook.report(on: copy, for: .init(pages: pages, hidden: .on(pages))) { _ in
          count += 1
          if count == 2 { withUnsafeCurrentTask { $0?.cancel() } }
        }
        return -1
      } catch is CancellationError {
        return count
      }
    }
    #expect(try await task.value == 2)
  }

  /// The app makes copies on threads that no task runs on, and there nobody is ever cancelled.
  @Test func everyStepStopsOnAThreadOfItsOwn() throws {
    let print = try packet(["P1", "P2", "P3"])
    var black = print
    for page in black.pages { try black.add(.blackout(CGRect(x: 60, y: 60, width: 80, height: 20)), to: page.id) }
    let (pages, pictures) = (print.pages, black.pages)
    let copy = try Export.data(for: pages)
    let steps: [(name: String, work: () throws -> Void)] = [
      ("a copy of print", { _ = try Export.data(for: pages) }),
      ("a copy of pictures", { _ = try Export.data(for: pictures) }),
      ("the last look", { _ = try LastLook.report(on: copy, for: .init(pages: pages, hidden: .on(pages))) }),
      ("the words in the file", { _ = try CopyFile(copy).says([SoughtWords("Ellis")], threads: 1) }),
    ]
    for step in steps {
      #expect(throws: CancellationError.self, "\(step.name)") { try Stopping.asking({ true }, step.work) }
      #expect(throws: Never.self, "\(step.name)") { try Stopping.asking({ false }, step.work) }
      // Nothing of that stays on the thread.
      #expect(throws: Never.self, "\(step.name)") { try step.work() }
    }
  }
}
