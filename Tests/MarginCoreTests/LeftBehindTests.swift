import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

/// What a file has that a copy of its pages can't carry.
struct LeftBehindTests {
  let folder: TemporaryFolder

  init() throws { folder = try TemporaryFolder() }

  private static let letter = "/MediaBox [0 0 612 792]"
  private static func note(_ kind: String, _ entries: String = "") -> String {
    "<< /Type /Annot /Subtype /\(kind) /Rect [10 10 60 30] \(entries) >>"
  }

  /// A page with these on it.
  private func page(_ notes: [String], extra: [String] = []) throws -> Page {
    let names = notes.indices.map { "\(6 + $0) 0 R" }.joined(separator: " ")
    let pdf = RawPDF.page("\(Self.letter) /Annots [\(names)]", extra: notes + extra)
    return try #require(try folder.open(pdf.data).pages.first)
  }

  @Test func isNothingOfAnOrdinaryPage() throws {
    #expect(try folder.open(RawPDF.pages(["ONE"]).data).pages[0].leavesBehind.isEmpty)
    // What is drawn on the page is in the copy with all that it says.
    let drawn = ["Popup", "FreeText", "Highlight", "Square", "Stamp"].map { kind in
      Self.note(kind, kind == "FreeText" ? "/Contents (On the page)" : "")
    }
    #expect(try page(drawn).leavesBehind.isEmpty)
  }

  @Test func namesWhatLiesOnThePage() throws {
    #expect(try page([Self.note("Link", "/A << /S /URI /URI (https://example.com) >>")]).leavesBehind == [.links])
    #expect(try page([Self.note("Text", "/Contents (Too dear)")]).leavesBehind == [.comments])
    #expect(try page([Self.note("Highlight", "/Contents (Ask them)")]).leavesBehind == [.comments])
    #expect(try page([Self.note("Widget", "/FT /Tx /T (Name) /V (Nora)")]).leavesBehind == [.fields])
    #expect(try page([Self.note("Widget", "/FT /Sig /T (Sign here)")]).leavesBehind == [.fields], "nobody has")
  }

  @Test func knowsADigitalSignatureWhereverItIs() throws {
    let value = "<< /Type /Sig /Filter /Adobe.PPKLite /ByteRange [0 10 20 10] /Contents <00> >>"
    #expect(try page([Self.note("Widget", "/FT /Sig /T (One) /V 7 0 R")], extra: [value]).leavesBehind == [.signature])
    // The field and what is seen of it can be apart.
    let parts = ["<< /FT /Sig /T (One) /V 8 0 R /Kids [6 0 R] >>", value]
    #expect(try page([Self.note("Widget", "/Parent 7 0 R")], extra: parts).leavesBehind == [.signature])
    // And nothing has to be seen of it.
    var pdf = RawPDF.pages(["ONE", "TWO"])
    pdf.objects.append("<< /FT /Sig /T (One) /V << /Type /Sig >> >>")
    pdf.objects[0] = "<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [\(pdf.objects.count) 0 R] >> >>"
    #expect(try folder.open(pdf.data).pages.map(\.leavesBehind) == [[.signature], [.signature]])
  }

  @Test func namesTheContentsForEachPage() throws {
    var pdf = RawPDF.pages(["ONE", "TWO"])
    let outlines = pdf.objects.count + 1
    pdf.objects[0] = "<< /Type /Catalog /Pages 2 0 R /Outlines \(outlines) 0 R >>"
    let empty = pdf
    pdf.objects += [
      "<< /Type /Outlines /First \(outlines + 1) 0 R /Last \(outlines + 1) 0 R /Count 1 >>",
      "<< /Title (Part one) /Parent \(outlines) 0 R /Dest [4 0 R /Fit] >>",
    ]
    #expect(try folder.open(pdf.data).pages.map(\.leavesBehind) == [[.contents], [.contents]])
    var without = empty
    without.objects.append("<< /Type /Outlines /Count 0 >>")
    #expect(try folder.open(without.data).pages[0].leavesBehind.isEmpty)
  }

  @Test func namesOtherFilesInThisOne() throws {
    #expect(try page([Self.note("FileAttachment")]).leavesBehind == [.attachments])
    var pdf = RawPDF.pages(["ONE"])
    let names = { (list: String) in
      "<< /Type /Catalog /Pages 2 0 R /Names << /EmbeddedFiles << /Names [\(list)] >> >> >>"
    }
    pdf.objects[0] = names("(bill.xml) << /Type /Filespec /F (bill.xml) >>")
    #expect(try folder.open(pdf.data).pages[0].leavesBehind == [.attachments])
    pdf.objects[0] = names("")
    #expect(try folder.open(pdf.data).pages[0].leavesBehind.isEmpty)
  }

  @Test func followsNothingWithoutAnEnd() throws {
    let loop = Self.note("Widget", "/Parent 6 0 R")
    #expect(try page([loop, "[6 0 R]", "null", "(text)", "3 0 R"]).leavesBehind == [.fields])
    let odd = RawPDF.page("\(Self.letter) /Annots 12", extra: [])
    #expect(try folder.open(odd.data).pages[0].leavesBehind.isEmpty)
  }

  @Test func remembersThePageUnderAPicture() throws {
    var packet = Packet(
      try folder.open(
        RawPDF.page("\(Self.letter) /Annots [6 0 R]", extra: [Self.note("Link", "/Dest [3 0 R /Fit]")]).data))
    #expect(packet.pages[0].leavesBehind == [.links])
    let picture = try PagePicture(PagesTests.picture(60, 80))
    try packet.replace(packet.pages[0].id, with: picture, size: CGSize(width: 612, height: 792))
    #expect(packet.pages[0].picture != nil && packet.pages[0].leavesBehind == [.links])
    #expect(try Packet([picture]).pages[0].leavesBehind.isEmpty)
  }
}
