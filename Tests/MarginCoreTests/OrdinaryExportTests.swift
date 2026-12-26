import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit
import Testing

@testable import MarginCore

/// Copies without anything blacked out: what is on the kept pages stays, and nothing else.
struct OrdinaryExportTests {
  let folder: TemporaryFolder
  var packet: Packet

  init() throws {
    folder = try TemporaryFolder()
    packet = Packet(try folder.open(LeakyPacket.data))
  }

  /// The other tests mean nothing unless the search can find every marker where it starts.
  @Test func theSearchFindsEveryMarkerInTheSource() throws {
    let all = LeakyPacket.keptMarkers + LeakyPacket.removedMarkers + LeakyPacket.hiddenMarkers
    #expect(try survivors(all, in: LeakyPacket.data) == all)
  }

  @Test mutating func aRemovedPageIsGone() throws {
    try packet.takeOut(packet.pages[1].id)
    let copy = try Export.data(for: packet.pages)
    #expect(try survivors(LeakyPacket.removedMarkers, in: copy) == [])
    #expect(try survivors(LeakyPacket.keptMarkers, in: copy) == LeakyPacket.keptMarkers)
    #expect(try text(of: copy).contains("TEXT-KEPT"))
  }

  @Test func anExtractedPageBringsNothingElse() throws {
    let copy = try Export.data(for: [packet.pages[0]])
    #expect(try survivors(LeakyPacket.removedMarkers, in: copy) == [])
    #expect(try survivors(LeakyPacket.keptMarkers, in: copy) == LeakyPacket.keptMarkers)
  }

  @Test func detailsThatCannotBeSeenAreLeftOut() throws {
    let copy = try Export.data(for: packet.pages)
    #expect(try survivors(LeakyPacket.hiddenMarkers, in: copy) == [])
  }

  @Test func anEarlierVersionOfAPageIsLeftOut() throws {
    let data = RawPDF.pages(["EARLIER"]).revised(
      object: 5, to: RawPDF.stream("BT /F1 18 Tf 72 700 Td (LATER) Tj ET"))
    let copy = try Export.data(for: folder.open(data, as: "revised.pdf").pages)
    #expect(try survivors(["EARLIER", "LATER"], in: copy) == ["LATER"])
  }

  @Test mutating func aPageAddedAndRemovedAgainIsGone() throws {
    try packet.append(folder.open(RawPDF.pages(["ADDED"]).data, as: "other.pdf"))
    try packet.takeOut(packet.pages[2].id)
    #expect(try !contains("ADDED", in: Export.data(for: packet.pages)))
  }

  @Test mutating func aRemovedPageComesBackWithUndo() throws {
    try packet.takeOut(packet.pages[1].id)
    packet.undo()
    #expect(try contains("REVISION-GONE", in: Export.data(for: packet.pages)))
  }

  @Test func theFileHasNoStructureBeyondItsPages() throws {
    let copy = try Export.data(for: packet.pages)
    let provider = try #require(CGDataProvider(data: copy as CFData))
    let document = try #require(CGPDFDocument(provider))
    let catalog = try #require(document.catalog)
    #expect(keys(of: catalog) == ["Pages", "Type"])
    #expect(try keys(of: #require(document.info)) == ["CreationDate", "ModDate", "Producer"])
    for number in 1...2 {
      let page = try #require(document.page(at: number)?.dictionary)
      #expect(keys(of: page) == ["Contents", "MediaBox", "Parent", "Resources", "Type"])
    }
  }

  private func keys(of dictionary: CGPDFDictionaryRef) -> [String] {
    var keys: [String] = []
    CGPDFDictionaryApplyBlock(
      dictionary,
      { key, _, _ in
        keys.append(String(cString: key))
        return true
      }, nil)
    return keys.sorted()
  }

  // MARK: Looks

  @Test(arguments: [
    "", "/Rotate 90", "/Rotate 180", "/Rotate 270", "/CropBox [140 90 380 420]",
    "/CropBox [140 90 380 420] /Rotate 90",
  ])
  mutating func theCopyLooksLikeTheWindow(_ entries: String) throws {
    let pdf = RawPDF.page(
      "/MediaBox [100 50 400 450] /Annots [6 0 R] \(entries)",
      content: """
        1 0 0 rg 100 50 40 20 re f 0 0 1 rg 360 430 40 20 re f
        0 g BT /F1 24 Tf 150 200 Td (Words) Tj ET
        """,
      extra: ["<< /Type /Annot /Subtype /Square /Rect [200 300 260 340] /IC [0 1 0] /F 4 >>"])
    packet = Packet(try folder.open(pdf.data, as: "page.pdf"))
    for mark in Self.oneOfEach { try packet.add(mark, to: packet.pages[0].id) }

    let page = packet.pages[0]
    let copy = try Export.data(for: [page])
    let document = try #require(PDFDocument(data: copy))
    let exported = try #require(document.page(at: 0))
    let (width, height) = (Int(page.size.width) * 2, Int(page.size.height) * 2)
    let onScreen = try Pixels(width: width, height: height) {
      $0.scaleBy(x: 2, y: 2)
      page.draw(in: $0)
    }
    let inCopy = try Pixels(width: width, height: height) {
      $0.scaleBy(x: 2, y: 2)
      exported.draw(with: .mediaBox, to: $0)
    }
    let blank = try Pixels(width: width, height: height) { _ in }
    #expect(onScreen.differences(from: blank) > 5_000)
    #expect(onScreen.differences(from: inCopy) < 100)
    #expect(try text(of: copy).contains("Words") && text(of: copy).contains("A note"))
  }

  @Test("A highlight leaves the print as dark as it is, on the page, in the copy and beside something black")
  func highlightsLieUnderThePrint() throws {
    let pdf = RawPDF.page("/MediaBox [0 0 300 400]", content: "0.1 g 60 200 40 20 re f")
    var packet = Packet(try folder.open(pdf.data, as: "page.pdf"))
    let id = packet.pages[0].id
    try packet.add(Mark(.highlight(Highlight([CGRect(x: 50, y: 195, width: 80, height: 30)]))), to: id)
    try packet.add(.highlighter([CGPoint(x: 50, y: 210), CGPoint(x: 80, y: 210)], width: 20), to: id)
    func check(_ pixels: Pixels, _ place: Comment) {
      #expect(pixels[90, 210].allSatisfy { abs(Int($0) - 26) < 12 }, place)
      let (paper, twice) = (pixels[115, 210], pixels[55, 215])
      #expect(paper[0] > 245 && (225...245).contains(paper[1]) && (140...165).contains(paper[2]), place)
      #expect(twice[2] < paper[2], place)
    }
    func copy(_ page: Page) throws -> Pixels {
      let document = try #require(PDFDocument(data: try Export.data(for: [page])))
      let exported = try #require(document.page(at: 0))
      return try Pixels(width: 300, height: 400) { exported.draw(with: .mediaBox, to: $0) }
    }
    check(try Pixels(width: 300, height: 400) { packet.pages[0].draw(in: $0) }, "on the page")
    check(try copy(packet.pages[0]), "in the copy")
    // With something black, the page goes out as a picture.
    try packet.add(.blackout(CGRect(x: 200, y: 20, width: 40, height: 20)), to: id)
    check(try copy(packet.pages[0]), "in a picture")
  }

  static let oneOfEach: [Mark] = [
    .pen([CGPoint(x: 20, y: 20), CGPoint(x: 40, y: 60), CGPoint(x: 60, y: 20)]),
    .signature(madeUpSignature, on: CGPoint(x: 80, y: 30), height: 30),
    .line(from: CGPoint(x: 150, y: 20), to: CGPoint(x: 200, y: 60)),
    .arrow(from: CGPoint(x: 20, y: 100), to: CGPoint(x: 90, y: 140)),
    .box(CGRect(x: 100, y: 100, width: 50, height: 30)),
    .circle(CGRect(x: 160, y: 100, width: 50, height: 30)),
    .highlighter([CGPoint(x: 40, y: 155), CGPoint(x: 120, y: 155)], width: 30),
    Mark(.text(TextNote("A note", topLeft: CGPoint(x: 60, y: 220), width: 100))),
    Mark(
      .answer(
        Answer(
          "42",
          place: .letters(
            [.init("4", at: CGPoint(x: 200, y: 180)), .init("2", at: CGPoint(x: 215, y: 180))],
            size: 14, angle: 0.05),
          area: CGRect(x: 195, y: 175, width: 40, height: 20)))),
    Mark(
      .answer(
        Answer(
          "yes", place: .tick(CGRect(x: 240, y: 175, width: 14, height: 14)),
          area: CGRect(x: 240, y: 175, width: 14, height: 14)))),
  ]

  @Test(arguments: [
    (0, CGRect(x: 40, y: 40, width: 240, height: 330)),
    (90, CGRect(x: 40, y: 20, width: 330, height: 240)),
    (180, CGRect(x: 20, y: 30, width: 240, height: 330)),
    (270, CGRect(x: 30, y: 40, width: 330, height: 240)),
  ])
  func aCroppedPageStaysCropped(_ rotation: Int, _ expected: CGRect) throws {
    let pdf = RawPDF.page(
      "/MediaBox [100 50 400 450] /CropBox [140 90 380 420] /Rotate \(rotation)")
    let copy = try Export.data(for: folder.open(pdf.data, as: "page.pdf").pages)
    let document = try #require(PDFDocument(data: copy))
    let page = try #require(document.page(at: 0))
    #expect(page.bounds(for: .cropBox) == expected)
    #expect(page.rotation == 0)
  }

  // MARK: Limits we tell people about
  // If one of these stops holding, the save panel, README.md and SECURITY.md can promise more.

  @Test func coveredAndCroppedTextStaysInAnOrdinaryCopy() throws {
    let pdf = RawPDF.page(
      "/MediaBox [0 0 300 400] /CropBox [0 100 300 400]",
      content: """
        BT /F1 18 Tf 20 350 Td (COVERED) Tj ET 0 g 0 340 200 30 re f
        BT /F1 18 Tf 20 20 Td (CROPPED) Tj ET
        BT 3 Tr /F1 18 Tf 20 200 Td (INVISIBLE) Tj ET
        """)
    let copy = try Export.data(for: folder.open(pdf.data, as: "page.pdf").pages)
    let hidden = ["COVERED", "CROPPED", "INVISIBLE"]
    #expect(try survivors(hidden, in: copy) == hidden)
  }

  @Test func detailsInsideAPhotoStayInAnOrdinaryCopy() throws {
    let photo = NSMutableData()
    let target = try #require(
      CGImageDestinationCreateWithData(photo, "public.jpeg" as CFString, 1, nil))
    let drawing = try #require(
      CGContext(
        data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let details = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "PHOTO-DETAIL"]]
    CGImageDestinationAddImage(
      target, try #require(drawing.makeImage()), details as CFDictionary)
    try #require(CGImageDestinationFinalize(target))

    let pdf = RawPDF.page(
      "/MediaBox [0 0 300 400]", content: "100 0 0 100 0 0 cm /Photo Do",
      resources: "/XObject << /Photo 6 0 R >>",
      extra: [
        RawPDF.stream(
          hex(photo as Data),
          "/Type /XObject /Subtype /Image /Width 8 /Height 8 /BitsPerComponent 8 /ColorSpace /DeviceRGB /Filter [/ASCIIHexDecode /DCTDecode]"
        )
      ])
    let source = try folder.open(pdf.data, as: "photo.pdf")
    #expect(try contains("PHOTO-DETAIL", in: Export.data(for: source.pages)))
  }

  /// macOS copies this kind of font whole, with every letter any page of the source used.
  @Test func aSharedFontStaysWholeInAnOrdinaryCopy() throws {
    let font = CTFontCreateWithName("STIXGeneral-Regular" as CFString, 12, nil)
    let letters = try #require(
      CTFontCopyTable(font, CTFontTableTag(kCTFontTableCFF), []) as Data?)
    var pdf = RawPDF.pages(["KEPT", "REMOVED"])
    pdf.objects[2] = """
      << /Type /Font /Subtype /Type1 /BaseFont /STIXGeneral-Regular /FirstChar 65 /LastChar 90
      /Widths [\(String(repeating: "700 ", count: 26))] /Encoding /WinAnsiEncoding
      /FontDescriptor \(pdf.objects.count + 1) 0 R >>
      """
    pdf.objects += [
      """
      << /Type /FontDescriptor /FontName /STIXGeneral-Regular /Flags 32 /ItalicAngle 0
      /FontBBox [-200 -300 1200 1000] /Ascent 900 /Descent -200 /CapHeight 700 /StemV 80
      /FontFile3 \(pdf.objects.count + 2) 0 R >>
      """,
      RawPDF.stream(hex(letters), "/Subtype /Type1C /Filter /ASCIIHexDecode"),
    ]
    let copy = try Export.data(for: [folder.open(pdf.data, as: "font.pdf").pages[0]])
    #expect(expanded(copy).contains(letters))
    #expect(try !contains("REMOVED", in: copy))
  }

  private func hex(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined() + ">"
  }

  @Test func noPages() {
    #expect(throws: Problem.nothingToExport) { try Export.data(for: []) }
  }
}
