import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import MarginCore

/// Copies with something blacked out, on every kind of page and in every format a picture can have.
struct PrintedPageTests {
  let folder: TemporaryFolder

  init() throws { folder = try TemporaryFolder() }

  // MARK: Turned and cropped pages

  /// A page with magenta where the secret is, green beside it, and blue where the crop cuts it off.
  private func coloured(_ entries: String) throws -> Packet {
    let pdf = RawPDF.page(
      "/MediaBox [100 50 400 450] \(entries)",
      content: """
        0 0 1 rg 100 50 300 35 re f 1 0 1 rg 180 140 60 25 re f 0 1 0 rg 180 175 60 25 re f
        BT /F1 12 Tf 0 g 184 147 Td (SECRET) Tj ET
        """)
    return Packet(try folder.open(pdf.data, as: "page.pdf"))
  }

  private static let secret = CGRect(x: 180, y: 140, width: 60, height: 25)
  private static let beside = CGRect(x: 180, y: 175, width: 60, height: 25)

  @Test(
    arguments: [0, 90, 180, 270], [0, 1, 2, 3])
  func blacksOutTurnedPages(_ rotation: Int, _ turns: Int) throws {
    for crop in ["", "/CropBox [150 90 380 420]"] {
      var packet = try coloured("/Rotate \(rotation) \(crop)")
      let id = packet.firstPage
      packet.turn([id], by: QuarterTurn(turns))
      let page = packet.pages[0]
      try packet.add(.blackout(Self.secret.applying(page.fromFile)), to: id)
      let copy = try Export.data(for: packet.pages)
      try expectOnlyTheSecretGone(copy, page, isCropped: !crop.isEmpty)

      // Covered first and turned afterwards comes to the same.
      var later = try coloured("/Rotate \(rotation) \(crop)")
      let area = Self.secret.applying(later.pages[0].fromFile)
      try later.add(.blackout(area), to: later.firstPage)
      later.turn([later.firstPage], by: QuarterTurn(turns))
      try expectOnlyTheSecretGone(Export.data(for: later.pages), page, isCropped: !crop.isEmpty)
    }
  }

  private func expectOnlyTheSecretGone(_ copy: Data, _ page: Page, isCropped: Bool) throws {
    let shown = page.crop ?? CGRect(origin: .zero, size: page.size)
    let copied = try #require(PDFDocument(data: copy)?.page(at: 0))
    #expect(copied.rotation == 0)
    #expect(copied.bounds(for: .mediaBox) == CGRect(origin: .zero, size: shown.size))
    #expect(copied.bounds(for: .cropBox) == copied.bounds(for: .mediaBox))

    let picture = try Pixels(storedOn: 1, of: copy)
    let scale = CGFloat(picture.width) / shown.width
    func pixels(_ inFile: CGRect) -> CGRect {
      let area = inFile.applying(page.fromFile).offsetBy(dx: -shown.minX, dy: -shown.minY)
      return CGRect(
        x: area.minX * scale, y: area.minY * scale, width: area.width * scale,
        height: area.height * scale)
    }
    let (secret, beside) = (pixels(Self.secret), pixels(Self.beside).insetBy(dx: 2, dy: 2))
    // Every pixel that may not be missed, and then every third one everywhere.
    for row in Int(secret.minY)..<Int(secret.maxY.rounded(.up)) {
      let columns = Int(secret.minX)..<Int(secret.maxX.rounded(.up))
      #expect(columns.allSatisfy { picture.isBlack($0, row) })
    }
    var (missed, spilled, kept, cut) = (0, 0, 0, 0)
    for row in stride(from: 0, to: picture.height, by: 3) {
      for column in stride(from: 0, to: picture.width, by: 3) {
        let colour = picture[column, row]
        let place = CGPoint(x: CGFloat(column) + 0.5, y: CGFloat(row) + 0.5)
        if colour == [0, 0, 0], !secret.insetBy(dx: -3, dy: -3).contains(place) { spilled += 1 }
        if colour == [0, 255, 0], beside.contains(place) { kept += 9 }
        if colour == [0, 0, 255] { cut += 9 }
        if colour[0] > 200, colour[1] < 60 { missed += 1 }
      }
    }
    #expect(missed == 0 && spilled == 0)
    #expect(CGFloat(kept) > beside.width * beside.height * 0.95)
    // What others can't see on a cropped page isn't in its picture either.
    #expect(isCropped ? cut == 0 : cut > 1_000)
  }

  @Test func aMarkOutsideTheCropStillMakesPictures() throws {
    var packet = try coloured("/CropBox [150 90 380 420]")
    try packet.add(.blackout(CGRect(x: 0, y: 0, width: 300, height: 35)), to: packet.firstPage)
    #expect(Export.isPicturesOnly(packet.pages))
    let copy = try Export.data(for: packet.pages)
    #expect(try text(of: copy).isEmpty)
    let picture = try Pixels(storedOn: 1, of: copy)
    #expect(picture.width < 1_000 && !picture.isBlack(5, 5))
  }

  // MARK: Nothing under the black has an effect

  /// The same page with different things in one place. `isPhoto` fills the rest with grain.
  private func copy(hiding secret: String, isPhoto: Bool) throws -> Data {
    var random = SeededRandom(seed: 5)
    let grain = (0..<90 * 120).map { _ in
      String(format: "%02x", Int.random(in: 60...250, using: &random))
    }.joined()
    let pdf = RawPDF.page(
      "/MediaBox [0 0 300 400]",
      content: """
        \(isPhoto ? "q 300 0 0 400 0 0 cm /Photo Do Q" : "")
        0 g BT /F1 14 Tf 40 300 Td (What everyone may read) Tj ET
        \(secret)
        """,
      resources: "/XObject << /Photo 6 0 R >>",
      extra: [
        RawPDF.stream(
          grain + ">",
          "/Type /XObject /Subtype /Image /Width 90 /Height 120 /BitsPerComponent 8 /ColorSpace /DeviceGray /Filter /ASCIIHexDecode"
        )
      ])
    var packet = Packet(try folder.open(pdf.data, as: "secret.pdf"))
    try packet.add(
      .blackout(CGRect(x: 40, y: 200, width: 200, height: 40)), to: packet.firstPage)
    return try Export.data(for: packet.pages)
  }

  /// If what was covered had any effect on the copy, even on how well it compresses or on which
  /// colours are in its table, two secrets would give two different files.
  @Test(arguments: [false, true]) func whatIsCoveredChangesNotASingleByte(_ isPhoto: Bool) throws {
    let secrets = [
      "", "BT /F1 20 Tf 0 g 45 210 Td (555-0104) Tj ET",
      "1 0 0 rg 45 205 180 30 re f 1 1 0 rg BT /F1 24 Tf 60 212 Td (Iban 12 34) Tj ET",
      (0..<60).map { "0.\($0 + 10) 0.5 0.\(90 - $0) rg \(50 + $0 * 3) 205 3 30 re f" }
        .joined(separator: " "),
    ]
    let copies = try secrets.map { try copy(hiding: $0, isPhoto: isPhoto) }
    #expect(try Pixels(storedOn: 1, of: copies[0]).isLossy == isPhoto)
    for copy in copies.dropFirst() {
      // The date and the identity of the file are the only things that may differ.
      #expect(copy.count == copies[0].count)
      #expect(Array(expanded(copy).dropFirst()) == Array(expanded(copies[0]).dropFirst()))
      let stored = try storedPicture(copy)
      #expect(try stored == storedPicture(copies[0]) && stored.count > 1_000)
    }
  }

  /// The picture as it lies in the file, still compressed.
  private func storedPicture(_ copy: Data) throws -> Data {
    let start = try #require(copy.range(of: Data("/Subtype /Image".utf8)))
    let body = try #require(copy.range(of: Data("stream".utf8), in: start.upperBound..<copy.count))
    let end = try #require(copy.range(of: Data("endstream".utf8), in: body.upperBound..<copy.count))
    return copy[body.upperBound..<end.lowerBound]
  }

  /// JPEG mixes each pixel with its neighbours, so this looks at what it left under the black.
  @Test func nothingShowsUnderTheBlackOfAPhoto() throws {
    let copy = try copy(hiding: "1 g 45 205 180 30 re f", isPhoto: true)
    let picture = try Pixels(storedOn: 1, of: copy)
    let scale = CGFloat(picture.width) / 300
    var (edge, middle) = (0, 0)
    for row in Int(200 * scale)..<Int(240 * scale) {
      for column in Int(40 * scale)..<Int(240 * scale) {
        let brightest = Int(picture[column, row].max() ?? 255)
        edge = max(edge, brightest)
        let isMiddle =
          (Int(200 * scale) + 17..<Int(240 * scale) - 17).contains(row)
          && (Int(40 * scale) + 17..<Int(240 * scale) - 17).contains(column)
        if isMiddle { middle = max(middle, brightest) }
      }
    }
    #expect(picture.isLossy && edge < 70 && middle <= 3)

    // And when it is drawn, the edge is sharp again.
    let page = try #require(PDFDocument(data: copy)?.page(at: 0))
    let drawn = try Pixels(width: 600, height: 800) {
      $0.scaleBy(x: 2, y: 2)
      page.draw(with: .mediaBox, to: $0)
    }
    for row in 400..<480 {
      #expect((80..<480).allSatisfy { drawn.isBlack($0, row) })
    }
  }

  // MARK: Looks and size

  /// Dense print, as in a lease.
  private func letter(size: CGFloat) -> Data {
    let words =
      "the tenant agrees to pay one thousand two hundred dollars on the first day of each month and to keep the premises in good repair"
      .split(separator: " ")
    var next = 0
    func line() -> String {
      (0..<Int(1_020 / size / 5.4)).map { _ in
        next += 1
        return String(words[(next * 7 + next / 9) % words.count])
      }.joined(separator: " ")
    }
    let lines = (0..<Int(640 / (size * 1.25))).map { index in
      "BT /F1 \(size) Tf 60 \(730 - CGFloat(index) * size * 1.25) Td (\(line())) Tj ET"
    }
    let content = lines.joined(separator: "\n")
    var pdf = RawPDF.pages(["", ""])
    pdf.objects[4] = RawPDF.stream(content)
    pdf.objects[6] = RawPDF.stream(content)
    return pdf.data
  }

  @Test func aTwoPageLetterIsSmall() throws {
    var packet = Packet(try folder.open(letter(size: 10.5), as: "letter.pdf"))
    try packet.add(.blackout(CGRect(x: 60, y: 500, width: 200, height: 14)), to: packet.firstPage)
    let copy = try Export.data(for: packet.pages)
    #expect(copy.count < 800_000, "It is \(copy.count) bytes.")
    let picture = try Pixels(storedOn: 1, of: copy)
    #expect(picture.width == 2550 && picture.height == 3300 && !picture.isLossy)
  }

  /// Against the letters as they should be, at four times the sharpness of a screen.
  @Test func smallPrintIsMuchSharperThanItWas() throws {
    var packet = Packet(try folder.open(letter(size: 6), as: "letter.pdf"))
    try packet.add(.blackout(CGRect(x: 60, y: 60, width: 200, height: 14)), to: packet.firstPage)
    let copied = try #require(
      PDFDocument(data: Export.data(for: packet.pages))?.page(at: 0))
    let page = packet.pages[0]
    /// A part of the page with 600 dots an inch.
    func part(_ draw: (CGContext) -> Void) throws -> Pixels {
      try Pixels(width: 800, height: 400) {
        $0.interpolationQuality = .high
        $0.scaleBy(x: 600 / 72, y: 600 / 72)
        $0.translateBy(x: -60, y: -690)
        draw($0)
      }
    }
    let ideal = try part { page.draw(in: $0) }
    let now = try part { copied.draw(with: .mediaBox, to: $0) }
    // What the first version made: 144 dots an inch.
    let old = try #require(
      CGContext(
        data: nil, width: 1224, height: 1584, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    old.setFillColor(CGColor(gray: 1, alpha: 1))
    old.fill(CGRect(x: 0, y: 0, width: 1224, height: 1584))
    old.scaleBy(x: 2, y: 2)
    page.draw(in: old)
    let picture = try #require(old.makeImage())
    let before = try part { $0.draw(picture, in: CGRect(x: 0, y: 0, width: 612, height: 792)) }
    func error(_ other: Pixels) -> Double {
      var sum = 0.0
      for row in 0..<400 {
        for column in 0..<800 {
          let step = Double(ideal[column, row][0]) - Double(other[column, row][0])
          sum += step * step
        }
      }
      return sum / 320_000
    }
    let (sharp, blurred) = (error(now), error(before))
    #expect(blurred > 400 && sharp < blurred * 0.6, "\(sharp) now, \(blurred) before")
  }

  /// Also when there are many, and so close to each other that only a computer sees it.
  @Test func keepsColoursExactly() throws {
    let content = (0..<40).map { index in
      "0.\(10 + index) 0.\(90 - index) 0.\(30 + index) rg \(index * 7) 100 7 200 re f"
    }.joined(separator: " ")
    var packet = Packet(
      try folder.open(RawPDF.page("/MediaBox [0 0 300 400]", content: content).data, as: "c.pdf"))
    let page = packet.pages[0]
    try packet.add(.blackout(CGRect(x: 10, y: 10, width: 20, height: 20)), to: page.id)
    let picture = try Pixels(storedOn: 1, of: Export.data(for: packet.pages))
    let scale = CGFloat(picture.width) / 300
    let ideal = try Pixels(width: picture.width, height: picture.height) {
      $0.scaleBy(x: scale, y: CGFloat(picture.height) / 400)
      page.draw(in: $0)
    }
    for index in 0..<40 {
      let column = Int((CGFloat(index) * 7 + 3.5) * scale)
      #expect(picture[column, 800] == ideal[column, 800])
    }
    #expect(picture[10, 10] == [255, 255, 255] && !picture.isLossy)
  }

  /// A soft shadow in 16 steps would look like a staircase.
  @Test func aSoftShadowIsTreatedAsAPhoto() throws {
    let content = (0..<250).map { step in
      "\(Double(step) / 250) g 0 \(Double(step) * 1.6) 300 1.7 re f"
    }.joined(separator: " ")
    var packet = Packet(
      try folder.open(RawPDF.page("/MediaBox [0 0 300 400]", content: content).data, as: "s.pdf"))
    try packet.add(.blackout(CGRect(x: 10, y: 10, width: 20, height: 20)), to: packet.firstPage)
    #expect(try Pixels(storedOn: 1, of: Export.data(for: packet.pages)).isLossy)
  }

  // MARK: Long documents

  @Test func reportsItsProgressAndCanBeCancelled() async throws {
    var packet = Packet(
      try folder.open(RawPDF.pages((1...12).map { "PAGE \($0)" }).data, as: "long.pdf"))
    let plain = packet.pages
    try packet.add(.blackout(CGRect(x: 60, y: 690, width: 50, height: 30)), to: packet.firstPage)
    for pages in [plain, packet.pages] {
      var parts: [Double] = []
      _ = try Export.data(for: pages) { parts.append($0) }
      #expect(parts.count == 12 && parts == parts.sorted() && parts.last == 1)

      let task = Task.detached {
        var count = 0
        do {
          _ = try Export.data(for: pages) { _ in
            count += 1
            if count == 3 { withUnsafeCurrentTask { $0?.cancel() } }
          }
          return -1
        } catch is CancellationError {
          return count
        }
      }
      #expect(try await task.value == 3)
    }
  }
}
