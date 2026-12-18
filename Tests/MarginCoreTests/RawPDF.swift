import CoreGraphics
import Foundation

/// Writes PDF files object by object, so tests can build ones no ordinary app would save.
struct RawPDF {
  /// Object 1 is the catalogue. Each entry is the text between `obj` and `endobj`.
  var objects: [String]
  var trailer = ""

  var data: Data {
    var out = "%PDF-1.7\n"
    var offsets: [Int] = []
    for (index, object) in objects.enumerated() {
      offsets.append(out.utf8.count)
      out += "\(index + 1) 0 obj\n\(object)\nendobj\n"
    }
    let start = out.utf8.count
    out += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
    for offset in offsets { out += Self.entry(offset) }
    out += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R \(trailer) >>\n"
    out += "startxref\n\(start)\n%%EOF\n"
    return Data(out.utf8)
  }

  /// The same file after a later save replaced one object, as many editors do it: the old version
  /// stays in the bytes.
  func revised(object number: Int, to object: String) -> Data {
    var out = data
    let before = String(decoding: out, as: UTF8.self)
    let previous = before.components(separatedBy: "startxref\n").last?.prefix { $0.isNumber } ?? "0"
    let offset = out.count
    out += Data("\(number) 0 obj\n\(object)\nendobj\n".utf8)
    let start = out.count
    out += Data("xref\n\(number) 1\n\(Self.entry(offset))".utf8)
    out += Data(
      "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R /Prev \(previous) \(trailer) >>\n".utf8)
    out += Data("startxref\n\(start)\n%%EOF\n".utf8)
    return out
  }

  private static func entry(_ offset: Int) -> String {
    let digits = String(offset)
    return String(repeating: "0", count: 10 - digits.count) + digits + " 00000 n \n"
  }

  static func stream(_ content: String, _ entries: String = "") -> String {
    "<< \(entries) /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream"
  }

  /// One page. `entries` goes in its page dictionary, which must include a `/MediaBox`. Objects in
  /// `extra` are numbered from 6.
  static func page(
    _ entries: String, content: String = "", resources: String = "", extra: [String] = []
  ) -> RawPDF {
    RawPDF(
      objects: [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        """
        << /Type /Page /Parent 2 0 R /Contents 4 0 R \(entries)
        /Resources << /Font << /F1 5 0 R >> \(resources) >> >>
        """,
        stream(content),
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
      ] + extra)
  }

  /// Letter-size pages with one line of text each.
  static func pages(_ lines: [String]) -> RawPDF {
    let kids = lines.indices.map { "\(4 + $0 * 2) 0 R" }.joined(separator: " ")
    var objects = [
      "<< /Type /Catalog /Pages 2 0 R >>",
      "<< /Type /Pages /Kids [\(kids)] /Count \(lines.count) /MediaBox [0 0 612 792] >>",
      "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    for (index, line) in lines.enumerated() {
      objects.append(
        """
        << /Type /Page /Parent 2 0 R /Contents \(5 + index * 2) 0 R
        /Resources << /Font << /F1 3 0 R >> >> >>
        """)
      objects.append(stream("BT /F1 18 Tf 72 700 Td (\(line)) Tj ET"))
    }
    return RawPDF(objects: objects)
  }
}

/// Two pages that share everything two pages can share, with a marker in every place a PDF can
/// keep something. Page 1 is the one to keep and page 2 the one to remove.
enum LeakyPacket {
  static let keptMarkers = ["TEXT-KEPT", "FORM-KEPT", "IMAGE-KEPT", "PATTERN-KEPT"]

  /// Only on page 2, or only about page 2.
  static let removedMarkers = [
    "TEXT-GONE", "FORM-GONE", "IMAGE-GONE", "PATTERN-GONE", "GLYPH-GONE", "COMMENT-GONE",
    "FIELDNAME-GONE", "FIELDVALUE-GONE", "BOOKMARK-GONE", "DESTINATION-GONE", "REVISION-GONE",
  ]

  /// Belongs to the file, or to the parts of page 1 that can't be seen.
  static let hiddenMarkers = [
    "BOOKMARK-KEPT", "INFO-TITLE", "INFO-AUTHOR", "INFO-CUSTOM", "20010203040506", "XMP-FILE",
    "XMP-PAGE", "PRIVATE-PAGE", "PRIVATE-FORM", "ATTACHMENT-NAME", "ATTACHMENT-BODY", "SCRIPT",
    "PAGE-LABEL", "LAYER-NAME", "COMMENT-KEPT", "FIELDNAME-KEPT", "ORPHAN",
  ]

  static var data: Data {
    let pageTwo = """
      BT /F1 18 Tf 20 350 Td (TEXT-GONE) Tj ET q 1 0 0 1 20 200 cm /FormTwo Do Q
      q 50 0 0 50 120 200 cm /ImageTwo Do Q /Pattern cs /PatternTwo scn 0 0 100 100 re f
      BT /F3 10 Tf 20 20 Td (b) Tj ET
      """
    return RawPDF(
      objects: [
        """
        << /Type /Catalog /Pages 2 0 R /Outlines 13 0 R /OpenAction [4 0 R /Fit]
        /Names << /Dests << /Names [(DESTINATION-GONE) [4 0 R /Fit]] >>
        /EmbeddedFiles << /Names [(ATTACHMENT-NAME) 16 0 R] >>
        /JavaScript << /Names [(js) << /S /JavaScript /JS (SCRIPT) >>] >> >>
        /AcroForm << /Fields [18 0 R 19 0 R] /DA (/F1 10 Tf) /DR << /Font << /F1 10 0 R >> >> >>
        /Metadata 20 0 R /PageLabels << /Nums [0 << /P (PAGE-LABEL) >>] >> >>
        """,
        """
        << /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 300 400]
        /Resources << /Font << /F1 10 0 R /F3 26 0 R >>
        /XObject << /FormOne 11 0 R /FormTwo 12 0 R /ImageOne 7 0 R /ImageTwo 8 0 R >>
        /Pattern << /PatternOne 9 0 R /PatternTwo 23 0 R >>
        /Properties << /Layer 24 0 R >> >> >>
        """,
        """
        << /Type /Page /Parent 2 0 R /Contents 5 0 R /Metadata 22 0 R
        /Annots [21 0 R 27 0 R 18 0 R] /PieceInfo << /App << /Private (PRIVATE-PAGE) >> >> >>
        """,
        "<< /Type /Page /Parent 2 0 R /Contents 6 0 R /Annots [17 0 R 19 0 R] >>",
        RawPDF.stream(
          """
          BT /F1 18 Tf 20 350 Td (TEXT-KEPT) Tj ET q 1 0 0 1 20 200 cm /FormOne Do Q
          q 50 0 0 50 120 200 cm /ImageOne Do Q /Pattern cs /PatternOne scn 0 0 100 100 re f
          BT /F3 10 Tf 20 20 Td (a) Tj ET
          """),
        RawPDF.stream(pageTwo),
        RawPDF.stream(
          "IMAGE-KEPT!!",
          "/Type /XObject /Subtype /Image /Width 4 /Height 3 /BitsPerComponent 8 /ColorSpace /DeviceGray /Metadata 22 0 R"
        ),
        RawPDF.stream(
          "IMAGE-GONE!!",
          "/Type /XObject /Subtype /Image /Width 4 /Height 3 /BitsPerComponent 8 /ColorSpace /DeviceGray"
        ),
        pattern("PATTERN-KEPT"),
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        RawPDF.stream(
          "BT /F1 9 Tf (FORM-KEPT) Tj ET",
          "/Type /XObject /Subtype /Form /BBox [0 0 90 20] /PieceInfo << /App << /Private (PRIVATE-FORM) >> >>"
        ),
        RawPDF.stream(
          "BT /F1 9 Tf (FORM-GONE) Tj ET", "/Type /XObject /Subtype /Form /BBox [0 0 90 20]"),
        "<< /Type /Outlines /First 14 0 R /Last 15 0 R /Count 2 >>",
        "<< /Title (BOOKMARK-KEPT) /Parent 13 0 R /Next 15 0 R /Dest [3 0 R /Fit] >>",
        "<< /Title (BOOKMARK-GONE) /Parent 13 0 R /Prev 14 0 R /Dest [4 0 R /Fit] >>",
        "<< /Type /Filespec /F (ATTACHMENT-NAME) /EF << /F 25 0 R >> >>",
        "<< /Type /Annot /Subtype /Text /Rect [10 10 30 30] /Contents (COMMENT-GONE) /P 4 0 R >>",
        field("KEPT", page: 3),
        field("GONE", page: 4),
        RawPDF.stream(
          """
          <x:xmpmeta xmlns:x='adobe:ns:meta/'>
          <rdf:RDF xmlns:rdf='http://www.w3.org/1999/02/22-rdf-syntax-ns#'>
          <rdf:Description xmlns:dc='http://purl.org/dc/elements/1.1/' rdf:about=''>
          <dc:title><rdf:Alt><rdf:li xml:lang='x-default'>XMP-FILE</rdf:li></rdf:Alt></dc:title>
          </rdf:Description></rdf:RDF></x:xmpmeta>
          """, "/Type /Metadata /Subtype /XML"),
        "<< /Type /Annot /Subtype /Link /Rect [10 10 60 30] /Dest [4 0 R /Fit] >>",
        RawPDF.stream("XMP-PAGE", "/Type /Metadata /Subtype /XML"),
        pattern("PATTERN-GONE"),
        "<< /Type /OCG /Name (LAYER-NAME) >>",
        RawPDF.stream("ATTACHMENT-BODY", "/Type /EmbeddedFile"),
        """
        << /Type /Font /Subtype /Type3 /FontBBox [0 0 1000 1000] /FontMatrix [0.001 0 0 0.001 0 0]
        /FirstChar 97 /LastChar 98 /Widths [1000 1000] /Resources << /Font << /F1 10 0 R >> >>
        /Encoding << /Differences [97 /a /b] >> /CharProcs << /a 28 0 R /b 29 0 R >> >>
        """,
        "<< /Type /Annot /Subtype /Text /Rect [9 9 30 30] /Contents (COMMENT-KEPT) /P 3 0 R >>",
        RawPDF.stream("1000 0 d0 0 0 500 500 re f"),
        RawPDF.stream("1000 0 d0 BT /F1 900 Tf (GLYPH-GONE) Tj ET"),
        """
        << /Title (INFO-TITLE) /Author (INFO-AUTHOR) /Custom (INFO-CUSTOM)
        /CreationDate (D:20010203040506Z) >>
        """,
        RawPDF.stream("ORPHAN"),
      ], trailer: "/Info 30 0 R"
    ).revised(
      object: 6, to: RawPDF.stream(pageTwo.replacing("TEXT-GONE", with: "REVISION-GONE")))
  }

  private static func pattern(_ text: String) -> String {
    RawPDF.stream(
      "BT /F1 9 Tf (\(text)) Tj ET",
      "/Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 90 20] /XStep 90 /YStep 20 /Resources << /Font << /F1 10 0 R >> >>"
    )
  }

  private static func field(_ name: String, page: Int) -> String {
    """
    << /Type /Annot /Subtype /Widget /FT /Tx /T (FIELDNAME-\(name)) /V (FIELDVALUE-\(name))
    /Rect [100 100 250 120] /P \(page) 0 R >>
    """
  }
}
