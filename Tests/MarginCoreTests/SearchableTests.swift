import CoreGraphics
import Foundation
import PDFKit
import Testing
import os

@testable import MarginCore

/// Copies made of pictures that can still be searched.
struct SearchableTests {
  let folder: TemporaryFolder
  var packet: Packet
  static let secret = CGRect(x: 70, y: 690, width: 100, height: 30)

  init() throws {
    folder = try TemporaryFolder()
    var pdf = RawPDF.pages(["SECRET", "PLAIN"])
    // Fine lines all over page 1, so that there is something to see wherever a test puts a word.
    let lines = stride(from: 1, to: 612, by: 3).map { "\($0) 0 m \($0) 792 l S" }
    pdf.objects[4] = RawPDF.stream(
      "0.7 G 0.5 w \(lines.joined(separator: " ")) BT /F1 18 Tf 72 700 Td (SECRET) Tj ET")
    packet = Packet(try folder.open(pdf.data))
    try packet.add(.blackout(Self.secret, text: "SECRET"), to: packet.firstPage)
  }

  /// Says whatever the test wants, and keeps what it was shown.
  private final class Reader: WordReader {
    let says: @Sendable (Int) -> [FoundWord]
    let shown = OSAllocatedUnfairLock<[FinishedPicture]>(initialState: [])

    init(_ says: @escaping @Sendable (Int) -> [FoundWord]) { self.says = says }

    func words(in picture: FinishedPicture) -> [FoundWord] {
      shown.withLock {
        $0.append(picture)
        return says($0.count)
      }
    }
  }

  private static func word(_ text: String, _ x: CGFloat, _ y: CGFloat, width: CGFloat = 60)
    -> FoundWord
  {
    FoundWord(text, in: CGRect(x: x, y: y, width: width, height: 14))
  }

  /// The copy of one page with its invisible words made visible and its picture taken off, by
  /// rewriting its drawing instructions. What is black in it is where the words are.
  private func wordsInInk(_ copy: Data) throws -> Pixels {
    var bytes = copy
    let instructions = try #require(
      expanded(copy).dropFirst().map { String(decoding: $0, as: UTF8.self) }
        .first { $0.contains("3 Tr") })
    let visible = instructions.replacing("3 Tr", with: "0 Tr").replacing("/Im1 Do", with: "")
    try #require(visible.contains("0 Tr") && !visible.contains(" Do"))
    let start = try #require(bytes.range(of: Data("<< /Filter /FlateDecode /Length".utf8)))
    let end = try #require(
      bytes.range(of: Data("endstream".utf8), in: start.upperBound..<bytes.count))
    // The places in its table of contents are wrong now. Readers then find the objects by looking.
    bytes.replaceSubrange(
      start.lowerBound..<end.upperBound, with: Data(RawPDF.stream(visible).utf8))
    let document = try #require(PDFDocument(data: bytes))
    let page = try #require(document.page(at: 0))
    return try Pixels(width: 1224, height: 1584) {
      $0.scaleBy(x: 2, y: 2)
      page.draw(with: .mediaBox, to: $0)
    }
  }

  @Test func isOffWithoutAReader() throws {
    #expect(try text(of: Export.data(for: packet.pages)).isEmpty)
  }

  @Test func isNotAskedAboutAnOrdinaryCopy() throws {
    let reader = Reader { _ in [Self.word("ADDED", 100, 100)] }
    let copy = try Export.data(for: [packet.pages[1]], searchableWith: reader)
    #expect(reader.shown.withLock { $0.count } == 0)
    #expect(try text(of: copy).contains("PLAIN") && !text(of: copy).contains("ADDED"))
  }

  @Test func wordsCanBeFoundWhereTheyAre() throws {
    let reader = Reader { page in
      page == 1
        ? [Self.word("Lease", 72, 500), Self.word("für", 140, 500), Self.word("東京", 200, 500)]
        : [Self.word("PLAIN", 72, 700)]
    }
    // It says something else each time it is asked, so the pages come one after another.
    let copy = try Export.data(for: packet.pages, searchableWith: reader, threads: 1)
    let document = try #require(PDFDocument(data: copy))
    #expect(document.string?.contains("Lease") == true && document.string?.contains("東京") == true)
    let found = try #require(document.findString("lease", withOptions: .caseInsensitive).first)
    let page = try #require(document.page(at: 0))
    let place = found.bounds(for: page)
    #expect(abs(place.minX - 72) < 3 && abs(place.maxX - 132) < 3)
    #expect(place.minY > 495 && place.maxY < 520)
    #expect(document.page(at: 1)?.string?.contains("PLAIN") == true)
  }

  /// The words are there to be found. Nobody should see them twice.
  @Test func wordsAreNotDrawn() throws {
    let plain = try Export.data(for: packet.pages)
    let reader = Reader { _ in [Self.word("VISIBLE?", 100, 400, width: 200)] }
    let copy = try Export.data(for: packet.pages, searchableWith: reader)
    func drawn(_ copy: Data) throws -> Pixels {
      let document = try #require(PDFDocument(data: copy))
      let page = try #require(document.page(at: 0))
      return try Pixels(width: 612, height: 792) { page.draw(with: .mediaBox, to: $0) }
    }
    #expect(try drawn(plain).differences(from: drawn(copy), tolerance: 0) == 0)
  }

  // MARK: It can't leak what it never saw

  /// It gets the picture after the black was written into it, and nothing else.
  @Test func theReaderIsOnlyShownTheFinishedPicture() throws {
    let reader = Reader { _ in [] }
    // One after another, so that they are shown in the order of the pages.
    let copy = try Export.data(for: packet.pages, searchableWith: reader, threads: 1)
    let shown = reader.shown.withLock { $0 }
    #expect(shown.count == 2 && shown[0].size == CGSize(width: 612, height: 792))
    for (index, picture) in shown.enumerated() {
      let stored = try Pixels(storedOn: index + 1, of: copy)
      let seen = try Pixels(width: picture.image.width, height: picture.image.height) {
        $0.draw(
          picture.image,
          in: CGRect(x: 0, y: 0, width: picture.image.width, height: picture.image.height))
      }
      #expect(seen.width == stored.width && seen.height == stored.height)
      // Both are the same, pixel for pixel, around and under the black.
      for row in stride(from: 2_800, to: 3_100, by: 3) {
        #expect((200..<900).allSatisfy { seen[$0, row] == stored[$0, row] })
      }
    }
    let scale = CGFloat(shown[0].image.width) / 612
    let black = try Pixels(width: shown[0].image.width, height: shown[0].image.height) {
      $0.scaleBy(x: scale, y: scale)
      $0.draw(shown[0].image, in: CGRect(origin: .zero, size: shown[0].size))
    }
    for row in Int(Self.secret.minY * scale)..<Int(Self.secret.maxY * scale) {
      let columns = Int(Self.secret.minX * scale)..<Int(Self.secret.maxX * scale)
      #expect(columns.allSatisfy { black.isBlack($0, row) })
    }
  }

  /// Whatever a reader claims, and however many words it finds around a black area, whichever way they run.
  @Test(arguments: 1...6) func noWordTouchesTheBlack(_ seed: UInt64) throws {
    let reader = Reader { _ in
      var random = SeededRandom(seed: seed)
      return (0..<400).map { index in
        FoundWord(
          "w\(index)",
          in: CGRect(
            x: .random(in: 20...300, using: &random), y: .random(in: 640...760, using: &random),
            width: .random(in: 1...60, using: &random), height: .random(in: 2...20, using: &random)),
          turn: QuarterTurn(index)
        )
      }
    }
    let copy = try Export.data(for: [packet.pages[0]], searchableWith: reader)
    let ink = try wordsInInk(copy)
    func count(_ area: CGRect) -> Int {
      (Int(area.minY * 2)..<Int(area.maxY * 2)).reduce(0) { total, row in
        total + (Int(area.minX * 2)..<Int(area.maxX * 2)).count { ink[$0, row][0] < 250 }
      }
    }
    #expect(count(CGRect(x: 20, y: 640, width: 400, height: 120)) > 2_000)
    #expect(count(Self.secret) == 0)
    let request = LastLook.Request(pages: [packet.pages[0]], isSearchable: true, hidden: Hidden(in: packet))
    #expect(findings(copy, request).contains(.textAtBlack(page: 1)) == false)
  }

  private func findings(_ copy: Data, _ request: LastLook.Request) -> [CopyMismatch.Finding] {
    do {
      _ = try LastLook.report(on: copy, for: request)
      return []
    } catch {
      return (error as? CopyMismatch)?.findings ?? []
    }
  }

  /// Words on both sides of a black area, as close as a reader would put them.
  @Test func wordsBesideABlackAreaAreKept() throws {
    let picture = try folder.open(
      RawPDF.page(
        "/MediaBox [0 0 612 792]",
        content: "BT /F1 12 Tf 72 700 Td (Phone 555-0104 and more to read here) Tj ET"
      ).data,
      as: "line.pdf")
    var packet = Packet(picture)
    let number = CGRect(x: 111, y: 697, width: 50, height: 13)
    try packet.add(.blackout(number, text: "555-0104"), to: packet.firstPage)
    let reader = Reader { _ in
      [
        FoundWord("Phone", in: CGRect(x: 72, y: 697, width: 35, height: 12)),
        FoundWord("and", in: CGRect(x: 164, y: 697, width: 20, height: 12)),
        FoundWord("more", in: CGRect(x: 187, y: 697, width: 28, height: 12)),
      ]
    }
    let copy = try Export.data(for: packet.pages, searchableWith: reader)
    let words = try text(of: copy).split(whereSeparator: \.isWhitespace)
    #expect(words == ["Phone", "and", "more"])
    #expect(findings(copy, .init(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))) == [])
    // Without saying so, words in it are a surprise.
    #expect(findings(copy, .init(pages: packet.pages, hidden: Hidden(in: packet))) == [.unexpectedText(page: 1)])
  }

  /// As close as a reader puts them. Without a space of their own they are one word to whoever searches the copy.
  @Test func wordsAreApart() throws {
    let reader = Reader { _ in
      [
        Self.word("the", 72, 500, width: 20), Self.word("day", 93, 500, width: 24),
        Self.word("before", 117.5, 501, width: 40), Self.word("below", 72, 484, width: 36),
      ]
    }
    let copy = try Export.data(for: packet.pages, searchableWith: reader)
    #expect(try text(of: copy).contains("the day before"))
    #expect(try text(of: copy).split(whereSeparator: \.isWhitespace).last == "below")
    #expect(findings(copy, .init(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))) == [])
  }

  /// Core Graphics writes some letters in another way than the rest, and then the space after them is a text of its own,
  /// which lies over nothing but paper. That is no reason to stop a copy.
  @Test(arguments: [
    ("850 €", "im"), ("Żółć", "są"), ("квартира", "дом"), ("ενοίκιο", "και"), ("→", "Seite"), ("butą", "į"),
    ("A→", "B→"), ("×", "1,900"),
  ])
  func aSpaceOfItsOwnStopsNothing(_ word: String, _ next: String) throws {
    for (width, gap) in [(24.0, 5.0), (60, 5), (60, 30), (110, 30)] {
      let after = 72 + width + gap
      let ink = "72 500 \(width) 14 re f \(after) 500 40 14 re f"
      let file = RawPDF.page("/MediaBox [0 0 612 792]", content: ink).data
      var packet = Packet(try folder.open(file, as: "\(word)-\(Int(after)).pdf"))
      try packet.add(.blackout(Self.secret, text: "SECRET"), to: packet.firstPage)
      let reader = Reader { _ in
        [Self.word(word, 72, 500, width: width), Self.word(next, after, 500, width: 40)]
      }
      let copy = try Export.data(for: packet.pages, searchableWith: reader)
      let request = LastLook.Request(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))
      #expect(findings(copy, request) == [], "\(word) \(next), \(width) wide and \(gap) apart")
      let said = try text(of: copy)
      #expect(said.contains(word) && said.contains(next), "\(said)")
    }
  }

  /// A reader gives a narrow letter more room than it needs, and so does type that is set wide. The space behind it stays.
  @Test(arguments: [("I", 9.0), ("it", 22), ("1.", 24), ("TOTAL", 130), ("wifi", 70), ("hi-fl", 90)])
  func narrowWordsKeepTheirSpace(_ word: String, _ width: CGFloat) throws {
    let next = 72 + width + 4
    let reader = Reader { _ in [Self.word(word, 72, 500, width: width), Self.word("costs", next, 500, width: 40)] }
    let copy = try Export.data(for: packet.pages, searchableWith: reader)
    let said = try text(of: copy)
    #expect(said.contains("\(word) costs"), "\(said)")
    let request = LastLook.Request(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))
    #expect(!findings(copy, request).contains(.unexpectedText(page: 1)))
  }

  /// The black stands between two words. Neither the text nor its instructions may differ by what is under it, or say how
  /// long that is, and no space is written over it or beside it. However the page was turned.
  @Test(arguments: 0..<4) func nothingIsWrittenForWhatIsBlack(_ turned: Int) throws {
    let turn = QuarterTurn(turned)
    let way = turn.transform(on: CGSize(width: 612, height: 792))
    func copied(_ secret: String, width: CGFloat) throws -> (text: String, written: [CopyContent.Text]) {
      let line = "1 0 0 rg 72 690 200 14 re f 0 g BT /F1 12 Tf 112 693 Td (\(secret)) Tj ET"
      let file = RawPDF.page("/MediaBox [0 0 612 792]", content: line).data
      var packet = Packet(try folder.open(file, as: "\(secret)-\(Int(width)).pdf"))
      let area = CGRect(x: 110, y: 690, width: width, height: 14)
      packet.turn([packet.firstPage], by: turn)
      try packet.add(.blackout(area.applying(way), text: secret), to: packet.firstPage)
      let reader = Reader { _ in
        [
          Self.word("the", 74, 690, width: 14), Self.word("day", 89, 690, width: 20),
          Self.word("before", area.maxX + 1, 690, width: 40),
        ].map { FoundWord($0.text, in: $0.area.applying(way), turn: turn) }
      }
      let copy = try Export.data(for: packet.pages, searchableWith: reader)
      #expect(findings(copy, .init(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))) == [])
      let document = try #require(CGDataProvider(data: copy as CFData).flatMap(CGPDFDocument.init))
      let written = CopyContent(try #require(document.page(at: 1))).texts
      #expect(written.count == 3 && !written.contains { $0.area.intersects(area.applying(way)) })
      return (try text(of: copy), written)
    }
    let short = try copied("Al", width: 60)
    let long = try copied("Bartholomew", width: 60)
    #expect(short.text == long.text && short.written.map(\.bytes) == long.written.map(\.bytes))
    #expect(short.written.map(\.area) == long.written.map(\.area))
    // And under a longer bar there is no more to copy than under a short one.
    let wide = try copied("Bartholomew", width: 110)
    #expect(wide.text == short.text && wide.written.map(\.bytes) == short.written.map(\.bytes))
    #expect(short.text.split(whereSeparator: \.isWhitespace) == ["the", "day", "before"])
    #expect(!short.text.contains("  "))
  }

  /// Print on its side can be found letter by letter where it is. Written across it, a number that was left on such a page
  /// lay squeezed into its height, and the last look took it for one that nobody can see.
  @Test(arguments: 1..<4) func wordsLieAlongTheirPrint(_ turned: Int) throws {
    let turn = QuarterTurn(turned)
    let size = CGSize(width: 612, height: 792)
    let line = "BT /F1 12 Tf 72 700 Td (1-800-155-0144) Tj 0 -200 Td (1-800-155-0144) Tj ET"
    let file = RawPDF.page("/MediaBox [0 0 612 792]", content: line).data
    var packet = Packet(try folder.open(file, as: "number-\(turned).pdf"))
    packet.turn([packet.firstPage], by: turn)
    // As wide as Helvetica is.
    let number = CGRect(x: 72, y: 497, width: 85.4, height: 13)
    let black = CGRect(x: 70, y: 695, width: 90, height: 16).applying(turn.transform(on: size))
    try packet.add(.blackout(black, text: "1-800-155-0144"), to: packet.firstPage)
    let left = number.applying(turn.transform(on: size))
    let reader = Reader { _ in [FoundWord("1-800-155-0144", in: left, turn: turn)] }
    let copy = try Export.data(for: packet.pages, searchableWith: reader)
    #expect(findings(copy, .init(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))) == [])

    let document = try #require(PDFDocument(data: copy))
    let page = try #require(document.page(at: 0))
    #expect(document.findString("1-800-155-0144", withOptions: []).count == 1)
    let part = try #require(document.findString("0144", withOptions: []).first).bounds(for: page)
    let end = CGRect(x: 130.7, y: 497, width: 26.7, height: 13).applying(turn.transform(on: size))
    #expect(abs(part.midX - end.midX) < 2 && abs(part.midY - end.midY) < 2, "\(part) and not \(end)")
  }

  /// PDFKit counts every word as high as the largest type on its line. Black on the next line lies in that and not on the
  /// word, and doesn't stop the copy, whichever way the lines run.
  @Test(arguments: 0..<4) func blackOnTheNextLineStopsNothing(_ turned: Int) throws {
    let turn = QuarterTurn(turned)
    let way = turn.transform(on: CGSize(width: 612, height: 792))
    let line = "BT /F1 22 Tf 72 500 Td (Bank) Tj /F1 9 Tf 80 0 Td (5529) Tj 0 -13 Td (5529) Tj ET"
    let file = RawPDF.page("/MediaBox [0 0 612 792]", content: line).data
    var packet = Packet(try folder.open(file, as: "bank-\(turned).pdf"))
    packet.turn([packet.firstPage], by: turn)
    let black = CGRect(x: 150, y: 485, width: 26, height: 11).applying(way)
    try packet.add(.blackout(black, text: "5529"), to: packet.firstPage)
    let left = CGRect(x: 152, y: 498.2, width: 20, height: 9)
    let reader = Reader { _ in
      [("Bank", CGRect(x: 72, y: 495.6, width: 51.4, height: 22)), ("5529", left)]
        .map { FoundWord($0.0, in: $0.1.applying(way), turn: turn) }
    }
    let copy = try Export.data(for: packet.pages, searchableWith: reader)
    let document = try #require(PDFDocument(data: copy))
    let page = try #require(document.page(at: 0))
    let area = try #require(document.findString("5529", withOptions: []).first).bounds(for: page)
    try #require(area.intersects(black) && !left.applying(way).intersects(black), "otherwise this shows nothing")
    #expect(findings(copy, .init(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))) == [])
  }

  /// Letters from another part of a font are a text of their own, and on its side each must lie over something as well.
  @Test(arguments: 1..<4) func lettersOfEveryKindCanLieOnTheirSide(_ turned: Int) throws {
    let words = [
      "Wiśniewski-Hale", "€25.00", "850 €", "Żółw.", "×10E3/uL", "Bảo-Anh", "5€.", "東京", "квартира", "العربية", "→",
    ]
    let latin = (0xC0...0xFF).compactMap(Unicode.Scalar.init).filter(\.properties.isAlphabetic).map { "a\($0)" }
    let turn = QuarterTurn(turned)
    var packet = packet
    packet.turn([packet.firstPage], by: turn)
    let size = packet.pages[0].size
    // In rows along the print, over a page that has lines all over.
    let upright = turn.isOnItsSide ? CGSize(width: size.height, height: size.width) : size
    let found = (words + latin).enumerated().flatMap { index, word in
      let (row, column) = (CGFloat(index / 3), CGFloat(index % 3))
      let area = CGRect(x: 30 + column * 180, y: 40 + row * 17, width: 60, height: 14)
      let next = CGRect(x: area.maxX + 5, y: area.minY, width: 40, height: 14)
      return [(word, area), ("costs", next)]
    }.map { FoundWord($0.0, in: $0.1.applying(turn.transform(on: upright)), turn: turn) }
    let copy = try Export.data(for: [packet.pages[0]], searchableWith: Reader { _ in found })
    let request = LastLook.Request(pages: [packet.pages[0]], isSearchable: true, hidden: Hidden(in: packet))
    #expect(findings(copy, request) == [])
    let said = try text(of: copy)
    #expect((words + latin).filter { !said.contains($0) } == [])
    #expect(["Żółw.", "5€.", "×10E3/uL", "aä", "aé", "añ"].filter { !said.contains("\($0) costs") } == [])
  }

  /// The reader can be off by a letter. A word of which a part would lie over nothing isn't written, and the rest can go.
  @Test func aPartOverNothingLeavesOutItsWord() throws {
    let ink = "300 420 14 40 re f 300 300 14 60 re f"
    let file = RawPDF.page("/MediaBox [0 0 612 792]", content: ink).data
    var packet = Packet(try folder.open(file, as: "rough.pdf"))
    try packet.add(.blackout(Self.secret, text: "SECRET"), to: packet.firstPage)
    let reader = Reader { _ in
      [
        FoundWord("€25.00", in: CGRect(x: 302, y: 422, width: 10, height: 60), turn: QuarterTurn(1)),
        FoundWord("total", in: CGRect(x: 299, y: 299, width: 16, height: 62), turn: QuarterTurn(1)),
      ]
    }
    let copy = try Export.data(for: packet.pages, searchableWith: reader)
    #expect(try text(of: copy).trimmingCharacters(in: .whitespacesAndNewlines) == "total")
    #expect(findings(copy, .init(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))) == [])
  }

  /// Core Graphics draws emoji as pictures, even where text is invisible.
  @Test func leavesOutEmoji() throws {
    let reader = Reader { _ in [Self.word("😀", 100, 400), Self.word("ok👍", 200, 400)] }
    let copy = try Export.data(for: [packet.pages[0]], searchableWith: reader)
    #expect(try text(of: copy).isEmpty)
    _ = try Pixels(storedOn: 1, of: copy)
  }

  /// Scripts that need fonts with thousands of letters, which a PDF writes in another way.
  @Test func knowsWhereLettersOfEveryScriptAre() throws {
    let words = ["Wörter", "한국어텍스트", "中文字符漢字", "हिन्दी", "العربية", "ไทย", "Ελλη"]
    let reader = Reader { _ in
      words.enumerated().map { Self.word($1, 100, 600 - CGFloat($0) * 30, width: 90) }
    }
    let copy = try Export.data(for: [packet.pages[0]], searchableWith: reader)
    let provider = try #require(CGDataProvider(data: copy as CFData))
    let document = try #require(CGPDFDocument(provider))
    let texts = CopyContent(try #require(document.page(at: 1))).texts
    for index in words.indices {
      let area = CGRect(x: 100, y: 600 - CGFloat(index) * 30, width: 90, height: 14)
      let written = texts.map(\.area).filter { abs($0.minY - area.minY) < 4 }
        .reduce(CGRect.null) { $0.union($1) }
      #expect(
        abs(written.minX - 100) < 4 && abs(written.maxX - 190) < 12, "\(words[index]): \(written)")
    }
  }

  @Test func leavesOutWhatCannotBeAWord() throws {
    let reader = Reader { _ in
      [
        FoundWord("NAN", in: CGRect(x: CGFloat.nan, y: 1, width: 10, height: 10)),
        FoundWord("ENDLESS", in: .infinite), FoundWord("NULL", in: .null),
        FoundWord("FLAT", in: CGRect(x: 50, y: 50, width: 10, height: 0)),
        FoundWord("OUTSIDE", in: CGRect(x: 600, y: 50, width: 50, height: 10)),
        FoundWord("  ", in: CGRect(x: 50, y: 50, width: 50, height: 10)),
        FoundWord("\u{0}\u{7}", in: CGRect(x: 50, y: 90, width: 50, height: 10)),
        FoundWord(
          String(repeating: "x", count: 9_000), in: CGRect(x: 50, y: 300, width: 50, height: 10)),
        Self.word("GOOD", 100, 400),
      ]
    }
    let copy = try text(of: Export.data(for: [packet.pages[0]], searchableWith: reader))
    #expect(copy.contains("GOOD") && copy.count < 300)
    #expect(!["NAN", "ENDLESS", "NULL", "FLAT", "OUTSIDE"].contains(where: copy.contains))
  }

  @Test func leavesOutWordsWhereNothingIs() throws {
    let reader = Reader { _ in
      [Self.word("PLAIN", 72, 697, width: 58), Self.word("ghost", 72, 300)]
    }
    let copy = try Export.data(for: packet.pages, searchableWith: reader)
    let second = try #require(PDFDocument(data: copy)?.page(at: 1))
    #expect(second.string?.trimmingCharacters(in: .whitespacesAndNewlines) == "PLAIN")
    #expect(findings(copy, .init(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))) == [])
  }

  /// Whoever gets a questionnaire in which every *Yes* can be copied but no *No* knows what is under the black.
  @Test func theWordsSayNothingOfAShortSecret() throws {
    func copied(_ secret: String) throws -> String? {
      var packet = Packet(try folder.open(RawPDF.pages([secret]).data, as: "short-\(secret).pdf"))
      try packet.add(.blackout(Self.secret, text: secret), to: packet.firstPage)
      try packet.add(
        .text("Yes No 5 1995", at: CGPoint(x: 72, y: 414), on: packet.pages[0]), to: packet.firstPage)
      let reader = Reader { _ in
        [
          Self.word("Yes", 74, 398, width: 18), Self.word("No", 96, 398, width: 14),
          Self.word("5", 114, 398, width: 6), Self.word("1995", 124, 398, width: 26),
        ]
      }
      let copy = try Export.data(for: packet.pages, searchableWith: reader)
      let request = LastLook.Request(pages: packet.pages, isSearchable: true, hidden: Hidden(in: packet))
      #expect(try LastLook.report(on: copy, for: request).searchablePages == [1])
      return try text(of: copy)
    }
    let all = try copied("Yes")
    #expect(try ["No", "5", "19"].allSatisfy { try copied($0) == all })
    #expect(all.map(HeldText.words) == ["yes", "no", "5", "1995"])
  }

  @Test func aReaderThatFailsMakesNoCopy() {
    struct Failing: WordReader {
      func words(in picture: FinishedPicture) throws -> [FoundWord] { throw Problem.unreadable }
    }
    #expect(throws: Problem.unreadable) {
      try Export.data(for: packet.pages, searchableWith: Failing())
    }
  }
}

struct HeldTextTests {
  @Test(arguments: [
    ("555-0104", "call 555 0104 today", true), ("555-0104", "Tel5550104", true),
    ("555-0104", "555 0105", false), ("Zoë Müller", "ZOE MULLER", true),
    ("Smith", "Smithson", false), ("Smith", "J. Smith,", true), ("1234", "51234", false),
    ("5", "5 May", true), ("5", "1995", false), ("", "anything", false), ("--", "a -- b", false),
    ("Account 4417 1234 56", "account 4417123456", true),
    ("Dispatch at MARGIN-PRIVATE-7319", "nothing but margin private 7319 here", true),
    ("Dispatch at MARGIN-PRIVATE-7319", "dispatch at noon", false),
    ("12 Elm Street", "12 Elm\nStreet", true), ("ﬁnal offer", "FINAL OFFER", true),
    ("cooper@mail.example", "Write to cooper@mail.example.", true), ("9 June 1994", "19 June 1994", false),
    // Letters beyond ASCII on one side, on the other, and on both.
    ("Kestrel 55501", "for \u{212A}estrel 55501 ß", true), ("\u{212A}estrel 55501", "kestrel 55501", true),
    ("Müller 55501", "Straße, muller 55501", true), ("Straße 55501", "in der Straße 55501", true),
    ("Straße 55501", "street 55501", false), ("555010", "Größe 5550 10", true), ("Σωκράτης", "ΣΩΚΡΑΤΗΣ", true),
  ])
  func findsItHoweverItIsWritten(_ held: String, _ text: String, _ isFound: Bool) {
    #expect(HeldText(held).isFound(in: text) == isFound)
    isTheSameWithAccents(HeldText(held), text, isFound)
  }

  /// Plain letters go a shorter way than others, and one that isn't plain makes no difference.
  private func isTheSameWithAccents(_ held: HeldText, _ text: String, _ isFound: Bool) {
    guard text.allSatisfy(\.isASCII), !text.contains("@"), !text.contains("/") else { return }
    #expect(held.isFound(in: text.replacing("e", with: "é").replacing("o", with: "ö")) == isFound)
  }

  @Test(
    "What goes on after a name decides whether it is still that name",
    arguments: [
      ("Cooper", "cooper1984@mail.example", true), ("Cooper", "Cooper2027", true), ("Cooper", "CooperJane", true),
      ("Cooper", "cooperj@mail.example", true), ("Cooper", "www.cooperandsons.example", true),
      ("Cooper", "https://a.example/cooperj", true),
      ("Cooper", "The Coopers", true), ("Cooper", "Cooper’s", true), ("Cooper", "MsCooper", true),
      ("Cooper", "they cooperate", false), ("Cooper", "COOPERATE", false), ("Cooper", "Cooperation 5", false),
      ("Hunter", "hunters and gatherers", false), ("Turner", "Turnerstown", false), ("Smith", "The Smiths", true),
      ("O’Brien", "Sean O'Brien", true), ("O'Brien", "OBRIEN", true), ("Ellermann", "Eller- mann", true),
      ("Ellermann", "Eller mann", false),
    ])
  func findsANameOfOneWord(_ name: String, _ text: String, _ isFound: Bool) {
    let held = HeldText(Hidden.Word(name: name, [.init(name, .alone)]))
    #expect(held.isFound(in: text) == isFound)
    isTheSameWithAccents(held, text, isFound)
  }

  @Test func aLabelBetweenTwoSignaturesIsNoSecondName() {
    let held = HeldText(Hidden.Word(name: "Daniel O'Rourke", [.init("Daniel", .alone), .init("O'Rourke", .alone)]))
    let places = held.places(among: .init("Daniel O'Rourke Tenant DANIEL P. O'ROURKE"))
    #expect(places.map(\.words) == [0..<2, 3..<6] && places.allSatisfy(\.isWhole))
    let mark = HeldText(Hidden.Word(name: "Grace Young", [.init("Grace", .paired), .init("Young", .paired)]))
    #expect(mark.places(among: .init("Grace Young, Mark Young, Grace Anne Young")).map(\.words) == [0..<2, 4..<7])
  }

  @Test func aPartThatNeedsCompanyCountsAfterATitle() {
    let held = HeldText(
      Hidden.Word(name: "Mei-Ling Ng", [.init("Mei", .alone), .init("Ling", .alone), .init("Ng", .paired)]))
    #expect(["Ms Ng", "Dr. Ng’s", "NG, MEI-LING", "Mei-Ling"].allSatisfy { held.isFound(in: $0) })
    #expect(!["Ng", "5 ng/mL", "ms ng", "the NG tube"].contains { held.isFound(in: $0) })
    let small = HeldText(Hidden.Word(name: "whitlock", [.init("whitlock", .anywhere)]))
    #expect(small.isFound(in: "Whitlock") && small.isFound(in: "for whitlock") && !small.isFound(in: "white lock"))
  }

  @Test(
    "The same letters are the same, however a file writes them",
    arguments: [
      ("Ayşe Yılmaz", "AYŞE YILMAZ"), ("Łukasz Nowak", "Lukasz Nowak"), ("Søren Holm", "Soren Holm"),
      ("Đorđe Petrović", "Dorde Petrovic"), ("Jörg Weiß", "JÖRG WEISS"), ("Sofia Griffin", "So\u{FB01}a Gri\u{FB03}n"),
      ("山田太郎", "\u{2F2D}\u{2F65}太郎"), ("葛城太郎", "葛\u{E0100}城太郎"), ("محمد علي", "محمّد عليّ"),
      ("محمد علي", "\u{FEE3}\u{FEA4}\u{FEE4}\u{FEAA} \u{FECB}\u{FEE0}\u{FEF2}"),
      ("Nora Ellis", "Nora El\u{200D}lis"), ("Nora Ellis", "Nora El\u{200B}lis"), ("Nora Ellis", "Nora El\u{AD}lis"),
      ("Sean O'Brien", "Sean O\u{2BC}Brien"), ("Kaʻiulani Kealoha", "Ka'iulani Kealoha"),
      ("555 010 4728", "\u{FF15}\u{FF15}\u{FF15}\u{FF10}\u{FF11}\u{FF10}\u{FF14}\u{FF17}\u{FF12}\u{FF18}"),
    ])
  func sameLetters(_ held: String, _ text: String) {
    // Not only a part of it, which could be enough for a name.
    #expect(HeldText(held).places(among: .init("Signed for \(text) today")).map(\.isWhole) == [true])
    #expect(HeldText(text).places(among: .init("Signed for \(held) today")).map(\.isWhole) == [true])
  }

  @Test func wordsAreTheSameOnBothWays() {
    let text = "The 2nd WATER bill of CooperJane2027, no. 12-345B: O'Neil & Sons (Ottawa) x1Y2 a.b.c"
    // An apostrophe is within a word there.
    #expect(HeldText.Said(text).words == HeldText.words(of: text.replacing("'", with: "")))
    let other = text.replacing("e", with: "é").replacing("a", with: "Å")
    #expect(HeldText.Said(other).words == HeldText.words(of: other.replacing("'", with: "")))
  }
}
