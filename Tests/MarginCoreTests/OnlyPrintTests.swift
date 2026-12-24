import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

/// Which pages are read back without the help of a dictionary: only those on which all that can be seen is letters of a
/// font. On every other page a name may stand as a picture, and one that was read wrongly would be missed.
struct OnlyPrintTests {
  let folder: TemporaryFolder
  init() throws { folder = try TemporaryFolder() }

  private static let words = "BT /F1 12 Tf 72 700 Td (Nora Ellis) Tj ET "
  private static let picture = RawPDF.stream(
    "x", "/Type /XObject /Subtype /Image /Width 1 /Height 1 /BitsPerComponent 8 /ColorSpace /DeviceGray")
  private static func form(_ content: String, _ resources: String = "") -> String {
    RawPDF.stream(
      content,
      "/Type /XObject /Subtype /Form /BBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> \(resources) >>")
  }

  private func takesForPrint(
    _ content: String, _ resources: String = "", _ extra: [String] = [], _ entries: String = ""
  )
    throws
    -> Bool
  {
    let file = RawPDF.page(
      "/MediaBox [0 0 612 792] \(entries)", content: Self.words + content, resources: resources, extra: extra)
    return try #require(Packet(try folder.open(file.data)).pages.first).isPrint
  }

  @Test(
    "Letters, rules and frames are print",
    arguments: [
      "", "72 690 400 0.5 re f", "72 500 400 90 re S 72 500 400 90 re f", "72 690 m 472 690 l S",
      "72 300 m 72 500 l 300 500 l 300 300 l h B", "q 72 690 20 20 re W n Q", "72 600 8 10 re n",
      "BT 1 Tr /F1 12 Tf 72 600 Td (Grace Young) Tj ET", "BT /F1 12 Tf 72 600 Td [(Gra) -20 (ce)] TJ ET",
      "0.2 g 1 0 0 rg q 2 0 0 2 0 0 cm 36 300 200 1 re f Q",
    ])
  func print(_ content: String) throws { #expect(try takesForPrint(content)) }

  @Test(
    "Whatever could be words without a font is none",
    arguments: [
      // A picture in the instructions, letters that nobody sees, and letters that something is seen through.
      "q 50 0 0 20 72 600 cm BI /W 1 /H 1 /BPC 8 /CS /G ID x EI Q", "BT 3 Tr /F1 12 Tf 72 600 Td (S1gned) Tj ET",
      "BT 7 Tr /F1 12 Tf 72 600 Td (Grace) Tj ET 0 0 612 792 re f",
      // Outlines: round, slanted, small, of many corners, turned, and cut out of a colour.
      "72 600 m 80 610 90 610 98 600 c f", "72 600 m 80 620 l S", "72 600 8 10 re f",
      "72 600 m 72 612 l 78 612 l S", "72 300 m 72 500 l 90 500 l 90 400 l 100 400 l 100 500 l 120 500 l 120 300 l f",
      "q 0.7 0.7 -0.7 0.7 300 300 cm 0 0 200 1 re f Q", "72 600 m 80 610 90 610 98 600 c W n 0 0 612 792 re f",
      // What a file can't really say.
      "/Nothing Do", "BT /Nothing 12 Tf 72 600 Td (Grace) Tj ET", "/Nothing gs",
    ])
  func noPrint(_ content: String) throws { #expect(try !takesForPrint(content)) }

  @Test("Pictures, patterns and masks are found wherever a file keeps them, and a form of letters is print")
  func whatThePageUses() throws {
    #expect(try takesForPrint("/Fm1 Do", "/XObject << /Fm1 6 0 R >>", [Self.form(Self.words)]))
    #expect(try !takesForPrint("/Im1 Do", "/XObject << /Im1 6 0 R >>", [Self.picture]))
    #expect(
      try !takesForPrint(
        "/Fm1 Do", "/XObject << /Fm1 6 0 R >>", [Self.form("/Im1 Do", "/XObject << /Im1 7 0 R >>"), Self.picture]))
    // One that draws itself, and never ends.
    #expect(
      try !takesForPrint("/Fm1 Do", "/XObject << /Fm1 6 0 R >>", [Self.form("/Fm1 Do", "/XObject << /Fm1 6 0 R >>")]))
    // The picture is there, and this page doesn't draw it.
    #expect(try takesForPrint("", "/XObject << /Im1 6 0 R >>", [Self.picture]))
    #expect(
      try !takesForPrint(
        "/Pattern cs /P1 scn 72 300 300 200 re f", "/Pattern << /P1 6 0 R >>",
        [
          RawPDF.stream(
            "0 0 1 1 re f", "/Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 4 4] /XStep 4 /YStep 4"
          )
        ]))
    #expect(
      try !takesForPrint(
        "/G1 gs 72 300 300 200 re f", "/ExtGState << /G1 << /SMask << /S /Luminosity /G 6 0 R >> >> >>",
        [Self.form(Self.words)]))
    #expect(try takesForPrint("/G1 gs", "/ExtGState << /G1 << /SMask /None /ca 1 >> >>"))
    #expect(
      try !takesForPrint(
        "BT /F3 12 Tf 72 600 Td (a) Tj ET", "/Font << /F1 5 0 R /F3 6 0 R >>",
        [
          "<< /Type /Font /Subtype /Type3 /FontBBox [0 0 9 9] /FontMatrix [0.1 0 0 0.1 0 0] /FirstChar 97 /LastChar 97 "
            + "/Widths [9] /Encoding << /Differences [97 /a] >> /CharProcs << /a 7 0 R >> >>",
          RawPDF.stream("9 0 d0 0 0 9 9 re f"),
        ]))
  }

  @Test("What another program or a person has put on a page can be handwriting, unless it only marks or covers words")
  func whatIsOnThePage() throws {
    func with(_ kind: String) throws -> Bool {
      try takesForPrint(
        "", "", ["<< /Type /Annot /Subtype /\(kind) /Rect [72 600 200 620] /Contents (Grace) >>"], "/Annots [6 0 R]")
    }
    #expect(try with("Link") && !with("FreeText") && !with("Square"))

    let area = CGRect(x: 72, y: 600, width: 90, height: 14)
    let file = try folder.open(RawPDF.page("/MediaBox [0 0 612 792]", content: Self.words).data, as: "marks.pdf")
    func with(_ mark: Mark) throws -> Bool {
      var packet = Packet(file)
      try packet.add(mark, to: packet.pages[0].id)
      return packet.pages[0].isPrint
    }
    for mark in [Mark.blackout(area), .whiteOut(area, paper: .white), Mark(.highlight(Highlight([area])))] {
      #expect(try with(mark), "\(mark.kind)")
    }
    for mark in [
      Mark.pen([area.origin, CGPoint(x: 90, y: 640)]), .box(area),
      Mark(.text(TextNote("Grace", topLeft: area.origin, width: 90))),
    ] {
      #expect(try !with(mark), "\(mark.kind)")
    }
    var packet = Packet(file)
    packet.setLabels(PageLabels(watermark: Watermark(words: "Draft")), named: "Watermark")
    #expect(!packet.pages[0].isPrint)
    // Nothing to read at all, and a photo.
    let bare = RawPDF.page("/MediaBox [0 0 612 792]", content: "72 690 400 1 re f")
    #expect(try !Packet(folder.open(bare.data, as: "bare.pdf")).pages[0].isPrint)
  }
}
