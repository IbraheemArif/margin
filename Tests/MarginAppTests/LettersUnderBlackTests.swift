import CoreGraphics
import CoreText
import Foundation
import MarginUI
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// Whether anything of a covered word can still be seen, and whether the app knows what nobody can read any more. Both are
/// about the ink of its letters: what a file says about the height of its font can be anything.
@MainActor
@Suite("Letters under black", .serialized)
struct LettersUnderBlackTests {
  /// Fonts whose accents, slanted ends or tails reach beyond what they say of themselves, and one that is tame.
  nonisolated static let fonts = [
    "Helvetica", "Courier", "Baskerville-Italic", "Georgia-Italic", "SnellRoundhand", "BradleyHandITCTT-Bold",
    "Verdana",
  ]

  /// The same lines on each page.
  private func paper(
    _ lines: [(String, CGFloat, CGFloat)], font: String, size: CGFloat, pages: Int = 1
  ) throws -> Data {
    try CoverDesk.drawn(
      Array(
        repeating: { context in
          for (text, x, y) in lines {
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(
              CTLineCreateWithAttributedString(
                NSAttributedString(
                  string: text,
                  attributes: [
                    .init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil)
                  ])), context)
          }
        }, count: pages))
  }

  /// How far the ink of a page reaches beyond its black, in points. Only near the black, because other words stay.
  private func lookingOut(on page: Page, near: CGRect) throws -> CGFloat {
    var bare = page
    bare.everyMark = page.everyMark.filter { !$0.isBlackout }
    let scale: CGFloat = 4
    let (width, height) = (Int(near.width * scale), Int(near.height * scale))
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setAllowsFontSmoothing(false)
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -near.minX, y: -near.minY)
    #expect(bare.draw(in: context))
    let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    var farthest: CGFloat = 0
    for row in 0..<height {
      for column in 0..<width where pixels[row * width + column] < 200 {
        let point = CGPoint(
          x: near.minX + (CGFloat(column) + 0.5) / scale, y: near.minY + (CGFloat(height - row) - 0.5) / scale)
        farthest = max(farthest, page.blackoutAreas.map { $0.distance(to: point) }.min() ?? .infinity)
      }
    }
    return farthest
  }

  @Test(
    "Nothing of a covered word looks out from under the black, whichever way the page lies", arguments: fonts, 0..<4)
  func printed(_ font: String, _ turn: Int) async throws {
    for (text, size) in [("Ågypj", 14), ("Ågypj", 40), ("Jeffrey", 40), ("Žofie", 24)] as [(String, CGFloat)] {
      let desk = try CoverDesk(paper([(text, 200, 500)], font: font, size: size))
      desk.model.change { $0.turn([$0.pages[0].id], by: QuarterTurn(turn)) }
      try await desk.click(text)
      let left = try lookingOut(on: desk.page(0), near: CGRect(origin: .zero, size: desk.page(0).size))
      #expect(left == 0, "\(text) of \(size) points looks out by \(left)")
      await desk.close()
    }
  }

  @Test(
    "Nor does anything look out from under what Find private has covered, whichever way the page lies",
    arguments: fonts,
    0..<4)
  func foundPrivately(_ font: String, _ turn: Int) async throws {
    for size in [12, 30] as [CGFloat] {
      let desk = try CoverDesk(
        paper([("Ms Ågot Žofiej", 72, 500), ("Mr Jeff Ågypj", 72, 400)], font: font, size: size))
      desk.model.change { $0.turn([$0.pages[0].id], by: QuarterTurn(turn)) }
      desk.model.beginHiding()
      try await desk.until("the list") { desk.model.hiding == nil || desk.model.hiding?.choice != nil }
      #expect(desk.model.hiding?.covered.count == 2, "\(desk.model.hiding?.covered.map(\.place.text) ?? [])")
      desk.model.hideWhatWasFound()
      try await desk.settle()
      let left = try lookingOut(on: desk.page(0), near: CGRect(origin: .zero, size: desk.page(0).size))
      #expect(left == 0, "\(font) of \(size) points, turned \(turn) times, looks out by \(left)")
      await desk.close()
    }
  }

  /// A word in the middle of a line at an angle. What looks out is measured on a page that has only this word, in the same
  /// place.
  private func lookingOut(of part: String, in text: String, _ font: String, _ size: CGFloat, at degrees: CGFloat)
    async throws
    -> CGFloat
  {
    let range = (text as NSString).range(of: part)
    func page(only: Bool) -> (CGContext) -> Void {
      { context in
        context.translateBy(x: 120, y: 200)
        context.rotate(by: degrees * .pi / 180)
        context.textPosition = .zero
        let string = NSMutableAttributedString(
          string: text,
          attributes: [
            .init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil),
            .init(kCTForegroundColorAttributeName as String): CGColor(gray: only ? 1 : 0, alpha: 1),
          ])
        if only {
          string.addAttribute(
            .init(kCTForegroundColorAttributeName as String), value: CGColor(gray: 0, alpha: 1), range: range)
        }
        CTLineDraw(CTLineCreateWithAttributedString(string), context)
      }
    }
    let desk = try CoverDesk(CoverDesk.drawn([page(only: false), page(only: true)]))
    try await desk.click(part)
    #expect(desk.black == [part])
    var only = desk.page(1)
    only.everyMark += desk.page(0).marks.filter(\.isBlackout)
    let left = try lookingOut(on: only, near: CGRect(origin: .zero, size: only.size))
    await desk.close()
    return left
  }

  @Test(
    "Letters at an angle are covered, and of accents and slanted ends no more looks out than SECURITY.md says",
    arguments: [0.5, 1, 2, 5, 30, 85, 89] as [CGFloat])
  func atAnAngle(_ degrees: CGFloat) async throws {
    for (font, size) in [("Verdana", 12), ("Helvetica", 20), ("Georgia-Italic", 12)] as [(String, CGFloat)] {
      for part in ["Ellis", "4417", "Ågypj"] {
        let left = try await lookingOut(of: part, in: "The Ellis and 4417 of Ågypj", font, size, at: degrees)
        #expect(left <= (part == "Ågypj" ? size * 0.14 : 0), "\(part) in \(font) looks out by \(left)")
      }
    }
  }

  @Test("Nor does the end of a slanted letter in the middle of a line, over the space behind it", arguments: fonts)
  func insideALine(_ font: String) async throws {
    let text = "Jeff of Wolf, my Žofie"
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, 34, nil)]))
    for word in PDFKitReader.words(in: text as NSString) {
      let desk = try CoverDesk(paper([(text, 40, 500)], font: font, size: 34))
      let ink = Lettering.reach(of: word.location..<word.upperBound, in: line).offsetBy(dx: 40, dy: 500)
      let place = CGPoint(
        x: 40 + CTLineGetOffsetForStringIndex(line, word.location, nil) / 2
          + CTLineGetOffsetForStringIndex(line, word.upperBound, nil) / 2, y: 508)
      try await desk.drag(from: place, to: place)
      let black = desk.page(0).blackoutAreas
      #expect(black.contains { $0.contains(ink) }, "\((text as NSString).substring(with: word)) at \(ink): \(black)")
      await desk.close()
    }
  }

  @Test("The same for what was typed here", arguments: fonts + ["Zapfino"], 0..<4)
  func typed(_ font: String, _ turn: Int) async throws {
    for (text, size) in [("Ågypj", 14), ("Jeffrey", 40)] as [(String, CGFloat)] {
      var note = TextNote(text, topLeft: CGPoint(x: 200, y: 560), width: 300, size: size)
      note.look = PrintLook(font: font)
      let answer = Answer(
        text, place: .letters([.init(text, at: CGPoint(x: 200, y: 500))], size: size, angle: 0),
        area: CGRect(x: 198, y: 490, width: 300, height: size * 1.4), look: note.look)
      for mark in [Mark(.text(note)), Mark(.answer(answer))] {
        let desk = try CoverDesk("Dear neighbours")
        desk.model.add(mark, to: desk.page(0).id)
        desk.model.change { $0.turn([$0.pages[0].id], by: QuarterTurn(turn)) }
        try await desk.click(text)
        let area = try #require(desk.page(0).marks.first { !$0.isBlackout }).frame.insetBy(dx: -40, dy: -40)
        #expect(try lookingOut(on: desk.page(0), near: area) == 0, "\(text) of \(size) points")
        #expect(desk.black == [text])
        await desk.close()
      }
    }
  }

  @Test("*Black out there too* leaves nothing of the word on the other page either")
  func elsewhere() async throws {
    let desk = try CoverDesk(paper([("Ågypj", 200, 500)], font: "Helvetica", size: 40, pages: 2))
    try await desk.click("Ågypj")
    try await desk.coverWhatIsOffered()
    #expect(try lookingOut(on: desk.page(1), near: CGRect(x: 150, y: 440, width: 200, height: 140)) == 0)
    await desk.close()
  }

  @Test("Nor do words that were selected first, and blacked out then")
  func selected() async throws {
    let desk = try CoverDesk(paper([("Ågypj Jeffrey", 200, 500)], font: "Baskerville-Italic", size: 40))
    let page = desk.page(0)
    let count = await desk.model.texts.text(of: page).count
    desk.model.wordSelection = WordSelection(
      page: page.id, anchor: 0..<0, head: WordPlace(page: page.id, index: count))
    desk.model.blackOutSelectedWords()
    try await desk.until("the black") { !desk.page(0).blackoutAreas.isEmpty }
    #expect(desk.page(0).blackoutAreas.count == 1)
    #expect(try lookingOut(on: desk.page(0), near: CGRect(x: 150, y: 440, width: 300, height: 140)) == 0)
    await desk.close()
  }

  @Test("The black over a line is one even bar, also if only one of its letters has an accent")
  func evenBar() async throws {
    let desk = try CoverDesk(paper([("Mark and Åsa Ångström paid", 72, 500)], font: "Helvetica", size: 14))
    try await desk.drag(from: CGPoint(x: 60, y: 505), to: CGPoint(x: 400, y: 505))
    #expect(desk.page(0).blackoutAreas.count == 1)
    #expect(try lookingOut(on: desk.page(0), near: CGRect(x: 60, y: 480, width: 300, height: 50)) == 0)
    await desk.close()
  }

  @Test("Several thin bars over a line hide it together, and page 2 is asked about it", arguments: [1, 2, 3, 4, 6])
  func thinBars(_ count: Int) async throws {
    let desk = try CoverDesk("Signed: moreno sousa", "The flat is let to moreno sousa in spring")
    let name = try await desk.words().filter { $0.text != "Signed:" }.reduce(CGRect.null) { $0.union($1.area) }
    // One goes over the small letters, from their feet to nearly their tops.
    let (low, high) = count == 1 ? (699.7, 704.7) : (name.minY, name.maxY)
    for bar in 0..<count {
      let height = (high - low) / CGFloat(count)
      let area = CGRect(x: name.minX - 2, y: low + height * CGFloat(bar), width: name.width + 4, height: height)
      let words = try await desk.words()
      desk.model.blackOut(
        [Cover(area: area, text: WordRange.text(under: area, with: desk.page(0).blackoutAreas, in: words))],
        on: desk.page(0).id)
    }
    try await desk.settle()
    #expect(desk.black.contains("moreno sousa"), "\(desk.black)")
    #expect(try await desk.question()?.contains("moreno sousa") == true)
    // The same if nobody had read the page while they were drawn.
    var packet = desk.model.packet
    for var mark in packet.pages[0].marks {
      mark.kind = .blackout(Blackout(try #require(mark.blackout).area))
      try packet.replace(mark)
    }
    let hidden = try await PDFKitReader().hidden(in: packet, leaving: packet.pages)
    #expect(hidden.words.map(\.text).contains("moreno sousa"))
    await desk.close()
  }

  @Test("A bar beside a word, or over another line, has no part in hiding it")
  func besideBars() {
    let word = CGRect(x: 100, y: 500, width: 60, height: 12)
    let bars = (0..<3).map { CGRect(x: 90, y: 500 + CGFloat($0) * 4, width: 80, height: 4) }
    #expect(
      bars.hidePart(of: word) && bars.allSatisfy { $0.hidesPart(of: word, with: bars) && !$0.hidesPart(of: word) })
    #expect(!Array(bars[0...0]).hidePart(of: word))
    // Two that don't lie over each other hide as much as each of them by itself.
    let ends = [CGRect(x: 90, y: 500, width: 30, height: 4), CGRect(x: 130, y: 504, width: 40, height: 4)]
    #expect(!ends.hidePart(of: word))
    #expect(!CGRect(x: 90, y: 480, width: 80, height: 14).hidesPart(of: word, with: []))
    #expect(!CGRect(x: 200, y: 500, width: 80, height: 14).hidesPart(of: word, with: bars))
  }

  /// A font that isn't in the file and says something of its height that can't be. It is drawn with one of this Mac.
  static func lying(_ ascent: Int, _ descent: Int, _ box: String) -> Data {
    let font = CTFontCreateWithName("Verdana" as CFString, 1_000, nil)
    let widths = (32...126).map { code -> String in
      var (letter, glyph, advance) = (UniChar(code), CGGlyph(0), CGSize.zero)
      CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1)
      CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
      return String(Int(advance.width))
    }.joined(separator: " ")
    func stream(_ text: String) -> String {
      let content = "BT /F1 14 Tf 72 700 Td (\(text)) Tj ET"
      return "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream"
    }
    let objects = [
      "<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [4 0 R 6 0 R] /Count 2 >>",
      """
      << /Type /Font /Subtype /TrueType /BaseFont /Verdana /Encoding /WinAnsiEncoding /FirstChar 32 /LastChar 126
      /Widths [\(widths)] /FontDescriptor << /Type /FontDescriptor /FontName /Verdana /Flags 32 /ItalicAngle 0
      /StemV 80 /CapHeight 700 /Ascent \(ascent) /Descent \(descent) /FontBBox [\(box)] >> >>
      """,
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents 5 0 R >>",
      stream("Philipp Jaeger"),
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents 7 0 R >>",
      stream("Signed for Philipp Jaeger in spring"),
    ]
    var (file, places) = ("%PDF-1.7\n", [Int]())
    for (index, object) in objects.enumerated() {
      places.append(file.utf8.count)
      file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
    }
    let table = file.utf8.count
    file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
    file += places.map { String(repeating: "0", count: 10 - String($0).count) + "\($0) 00000 n \n" }.joined()
    file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(table)\n%%EOF\n"
    return Data(file.utf8)
  }

  @Test(
    "Letters are where they are seen, whatever the file says about its font",
    arguments: [(0, 0, "0 0 0 0"), (500, -100, "0 -100 1000 500"), (3_000, -1_800, "-500 -1800 4000 3000")])
  func lyingFont(_ font: (ascent: Int, descent: Int, box: String)) async throws {
    let desk = try CoverDesk(Self.lying(font.ascent, font.descent, font.box))
    try await desk.dragLine()
    #expect(try lookingOut(on: desk.page(0), near: CGRect(x: 60, y: 680, width: 300, height: 40)) == 0)
    desk.model.undo()
    // By hand, over all that somebody sees of it.
    let area = CGRect(x: 70, y: 696.5, width: 120, height: 15)
    let words = try await desk.words()
    desk.model.blackOut([Cover(area: area, text: WordRange.text(under: area, in: words))], on: desk.page(0).id)
    #expect(desk.black == ["Philipp Jaeger"])
    #expect(try await desk.question() != nil)
    await desk.close()
  }
}
