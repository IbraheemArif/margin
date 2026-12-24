import CoreGraphics
import CoreText
import Foundation
import PDFKit
import Testing

@testable import MarginCore

/// Words that are blacked out on page 1 and were left on page 2, because the person wants it so.
///
/// Such a copy may go. Everything else that says the same words still stops it, also when the
/// person left them somewhere.
struct LeftPlacesTests {
  let folder: TemporaryFolder
  var packet: Packet
  static let held = "Nora Ellis"
  static let number = "5550104728"
  static let whole = CGRect(x: 0, y: 0, width: 612, height: 792)

  init() throws {
    folder = try TemporaryFolder()
    let pages = RawPDF.pages([
      "Let to Nora Ellis under 5550104728", "Signed, Nora Ellis, for 5550104728",
      "Nobody at all",
    ])
    packet = Packet(try folder.open(pages.data))
  }

  // MARK: What the app does before the last look

  private func words(on page: Page) throws -> [FoundWord] {
    let (file, index) = try #require(page.source)
    return file.withPage(index) { content in
      let text = (content.string ?? "") as NSString
      var found: [FoundWord] = []
      var from = 0
      for word in (text as String).split(whereSeparator: \.isWhitespace) {
        let range = text.range(
          of: String(word), range: NSRange(location: from, length: text.length - from))
        from = range.upperBound
        let area = content.selection(for: range)?.bounds(for: content) ?? .null
        found.append(FoundWord(String(word), in: area.applying(page.fromFile)))
      }
      return found
    } ?? []
  }

  private func places(_ pages: [Page]) throws -> [LastLook.Place] {
    let held = Set(pages.flatMap(\.coveredWords)).map { HeldText($0) }
    return try pages.flatMap {
      try LastLook.places(of: held, on: $0.id, among: words(on: $0))
    }
  }

  /// Blacks out words on page 1, as the window does.
  private func covering(_ text: String, on number: Int = 0) throws -> Packet {
    var packet = packet
    let page = packet.pages[number]
    let place = try #require(
      LastLook.places(of: [HeldText(text)], on: page.id, among: words(on: page)).first)
    let area = place.areas.reduce(CGRect.null) { $0.union($1) }
    try packet.add(.blackout(area.insetBy(dx: -1, dy: -2), text: text), to: page.id)
    return packet
  }

  private struct Reader: WordReader {
    /// What is written on each page, and which page a picture shows is told by its words alone.
    let pages: [[FoundWord]]
    let count = Counter()

    final class Counter: @unchecked Sendable {
      // Exports ask for one page after another.
      var next = 0
    }

    func words(in picture: FinishedPicture) -> [FoundWord] {
      defer { count.next += 1 }
      return pages[count.next]
    }
  }

  private func export(_ packet: Packet) throws -> Data {
    try Export.data(
      for: packet.pages, searchableWith: Reader(pages: packet.pages.map { try words(on: $0) }), threads: 1)
  }

  private func look(
    at copy: Data, _ packet: Packet, knowing places: [LastLook.Place]? = nil
  ) throws -> CopyReport {
    let known = try places ?? self.places(packet.pages)
    return try LastLook.report(
      on: copy, for: .init(pages: packet.pages, isSearchable: true, hidden: .on(packet.pages, knowing: known)))
  }

  private func findings(
    _ copy: Data, _ packet: Packet, knowing places: [LastLook.Place]? = nil
  ) throws -> [CopyMismatch.Finding] {
    do {
      _ = try look(at: copy, packet, knowing: places)
      return []
    } catch let mismatch as CopyMismatch { return mismatch.findings }
  }

  // MARK: What may go

  @Test(arguments: [held, number]) func saysWhereTheWordsWereLeft(_ text: String) throws {
    let packet = try covering(text)
    let copy = try export(packet)
    let report = try look(at: copy, packet)
    #expect(report.alsoWritten == [.init(page: 2, text: text)])
    #expect(report.blackAreas == 1 && report.searchablePages == [1, 2, 3])
    // Nobody looked beforehand, and it says so all the same: the words can be read there.
    #expect(try look(at: copy, packet, knowing: []).alsoWritten == [.init(page: 2, text: text)])
  }

  @Test func saysNothingOnceBothAreCovered() throws {
    var packet = try covering(Self.held)
    let other = try #require(try places(packet.pages).last)
    let area = other.areas.reduce(CGRect.null) { $0.union($1) }
    try packet.add(.blackout(area, text: Self.held), to: other.page)
    #expect(try look(at: export(packet), packet).alsoWritten.isEmpty)
  }

  /// A word that says the same by being a part of something longer, and the number in a longer text.
  @Test func knowsThePartsThatGiveSomethingAway() throws {
    let page = packet.pages[1].id
    let words = ["Account", "4417", "99-01,", "front-door", "Whitlocks"].enumerated().map {
      FoundWord($1, in: CGRect(x: CGFloat($0) * 100, y: 500, width: 80, height: 12))
    }
    func found(_ text: String) -> [[CGFloat]] {
      LastLook.places(of: [HeldText(text)], on: page, among: words).map { $0.areas.map(\.minX) }
    }
    #expect(found("4417 9901") == [[100, 200]] && found("Whitlock") == [[400]])
    #expect(found("front") == [[300]] && found("Whit") == [])
    var packet = packet
    try packet.add(.blackout(Self.whole, text: "Let under 4417-9901"), to: packet.firstPage)
    try packet.add(.blackout(Self.whole, text: "at"), to: packet.firstPage)
    let hidden = Hidden(in: packet)
    #expect(hidden.isLookedFor && hidden.places(on: page, among: words).map(\.isWhole) == [false])
  }

  // MARK: What still stops a copy

  /// The area says what it covers and lies beside it, as 0.9.1 could leave one that was moved. That isn't a choice, it is a
  /// mistake.
  @Test func stopsWhenTheBlackMissedTheWords() throws {
    var packet = try covering(Self.held)
    let area = try #require(packet.pages[0].marks.first).frame
    packet.delete(marks: packet.pages[0].marks.map(\.id))
    try packet.add(.blackout(area.offsetBy(dx: 0, dy: -60), text: Self.held), to: packet.firstPage)
    let found = try findings(export(packet), packet)
    #expect(found.contains(.heldText(Self.held, page: 1)))
    #expect(found.contains(.heldText(Self.held, page: 2)))
  }

  /// A copy that looks right, with words that only a computer finds.
  private func tampered(
    _ packet: Packet, _ extra: [(word: String, place: CGPoint)], on number: Int = 1,
    picture other: ((CGContext) -> Void)? = nil
  ) throws -> Data {
    let data = NSMutableData()
    var box = Self.whole
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    for (index, page) in packet.pages.enumerated() {
      context.beginPDFPage(nil)
      var image = try PrintedPage(page, number: index + 1).image
      if index == number, let other {
        let canvas = try #require(
          CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        canvas.scaleBy(x: CGFloat(image.width) / 612, y: CGFloat(image.height) / 792)
        canvas.draw(image, in: Self.whole)
        other(canvas)
        image = try #require(canvas.makeImage())
      }
      context.draw(image, in: Self.whole)
      context.setTextDrawingMode(.invisible)
      for (word, place) in index == number ? extra : [] {
        context.textMatrix = .identity
        context.textPosition = place
        CTLineDraw(
          CTLineCreateWithAttributedString(
            Lettering.attributed(word, size: 15, colour: nil)), context)
      }
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  private func spot(_ packet: Packet) throws -> CGPoint {
    let place = try #require(try places(packet.pages).last { $0.page == packet.pages[1].id })
    let first = try #require(place.areas.first)
    return CGPoint(x: first.minX, y: first.minY + 4)
  }

  @Test func isNotFooledByWordsInThePlaceWhereTheyStand() throws {
    let packet = try covering(Self.held)
    // To see that the copies below are stopped for what is wrong with them, and not for how they
    // are made.
    let place = try spot(packet)
    #expect(try findings(tampered(packet, [(Self.held, place)]), packet) == [])
  }

  /// A good reader reads a signature. It is there because the person signed.
  @Test func aSignatureMaySayTheName() throws {
    var packet = try covering(Self.held)
    let name = Mark.signature(madeUpSignature, on: CGPoint(x: 100, y: 200), height: 60)
    try packet.add(name, to: packet.pages[2].id)
    let inside = CGPoint(x: name.frame.minX + 4, y: name.frame.midY - 6)
    let copy = try tampered(packet, [(Self.held, inside)], on: 2)
    let pages = try look(at: copy, packet).alsoWritten.map(\.page)
    #expect(pages == [2, 3])
    // Beside it nothing can be read, and without a word that is covered nothing may be left.
    let beside = CGPoint(x: name.frame.maxX + 20, y: name.frame.midY)
    let other = try findings(tampered(packet, [(Self.held, beside)], on: 2), packet)
    #expect(other.contains(.heldText(Self.held, page: 3)))
    #expect(try findings(copy, packet, knowing: []).contains(.heldText(Self.held, page: 3)))
  }

  @Test func aSignatureSaysNoNumber() throws {
    var packet = try covering(Self.number)
    let name = Mark.signature(madeUpSignature, on: CGPoint(x: 100, y: 200), height: 60)
    try packet.add(name, to: packet.pages[2].id)
    let inside = CGPoint(x: name.frame.minX + 4, y: name.frame.midY - 6)
    // It isn't taken for a part of the name, so the person is told about it.
    let report = try look(at: tampered(packet, [(Self.number, inside)], on: 2), packet)
    #expect(report.alsoWritten.contains(.init(page: 3, text: Self.number)))
  }

  @Test func whatWasTypedIsKnownWithItsPlace() throws {
    var packet = packet
    let id = packet.firstPage
    try packet.add(
      .text("Ask Nora Ellis\nabout the cat", at: CGPoint(x: 80, y: 500), on: packet.pages[0]),
      to: id)
    let squares = (0..<3).map {
      Answer.Run(String("4ab".dropFirst($0).first ?? " "), at: CGPoint(x: 80 + $0 * 20, y: 300))
    }
    try packet.add(
      Mark(
        .answer(
          Answer(
            "4ab", place: .letters(squares, size: 12, angle: 0),
            area: CGRect(x: 76, y: 296, width: 60, height: 20)))), to: id)
    try packet.add(.box(CGRect(x: 9, y: 9, width: 20, height: 20)), to: id)
    let typed = packet.pages[0].typed.map(\.words)
    #expect(
      typed.map { $0.map(\.text) } == [["Ask", "Nora", "Ellis", "about", "the", "cat"], ["4ab"]])
    #expect(
      typed[0][1].area.minX > typed[0][0].area.maxX && typed[0][3].area.maxY < typed[0][0].area.midY
    )
    #expect(abs(typed[1][0].area.minX - 80) < 1 && typed[1][0].area.maxX > 120)
    // They turn with the page.
    packet.turn([id])
    let turned = packet.pages[0].typed.map(\.words)
    #expect(turned[0][1].area.height > turned[0][1].area.width)
    #expect(turned[1][0].area.height > turned[1][0].area.width)
  }

  @Test func stopsWordsAnywhereElse() throws {
    let packet = try covering(Self.held)
    let place = try spot(packet)
    // Over words that can be seen it is named, on whichever page.
    for page in [1, 2] {
      let copy = try tampered(packet, [(Self.held, CGPoint(x: 75, y: 704))], on: page)
      #expect(try look(at: copy, packet).alsoWritten.contains(.init(page: page + 1, text: Self.held)))
    }
    for (extra, page) in [
      // Where nothing can be seen.
      (CGPoint(x: 200, y: 300), 1),
      // Over the line they stand on, and under it.
      (CGPoint(x: place.x, y: place.y + 14), 1), (CGPoint(x: place.x, y: place.y - 14), 1),
    ] {
      let copy = try tampered(packet, [(Self.held, extra)], on: page)
      let found = try findings(copy, packet)
      #expect(found.contains(.heldText(Self.held, page: page + 1)), "\(extra) on \(page): \(found)")
      // Also if they stand where they were left as well.
      if page == 1 {
        let both = try tampered(packet, [(Self.held, place), (Self.held, extra)])
        #expect(try findings(both, packet).contains(.heldText(Self.held, page: 2)), "\(extra)")
      }
    }
  }

  @Test func stopsWordsUnderTheBlack() throws {
    let packet = try covering(Self.held)
    let black = try #require(packet.pages[0].marks.first).frame
    let copy = try tampered(
      packet, [(Self.held, CGPoint(x: black.minX + 2, y: black.minY + 5))], on: 0)
    let found = try findings(copy, packet)
    #expect(found.contains(.heldText(Self.held, page: 1)) && found.contains(.textAtBlack(page: 1)))
    // And if someone claims that this was one of the places.
    var claimed = try places(packet.pages)
    claimed.append(.init(page: packet.pages[0].id, areas: [black], text: Self.held))
    #expect(try findings(copy, packet, knowing: claimed).contains(.heldText(Self.held, page: 1)))
  }

  /// The words are in the copy where they were left, but nobody can see them there.
  @Test(arguments: [
    CGColor(gray: 1, alpha: 1), CGColor(srgbRed: 0.8, green: 0.9, blue: 1, alpha: 1),
  ])
  func stopsWordsThatWereHidden(_ paint: CGColor) throws {
    let packet = try covering(Self.held)
    let copy = try tampered(packet, [(Self.held, try spot(packet))]) { context in
      context.setFillColor(paint)
      context.fill(CGRect(x: 60, y: 690, width: 400, height: 40))
    }
    #expect(try findings(copy, packet).contains(.heldText(Self.held, page: 2)))
  }

  /// The same for a part of them, if whoever found them only said on which line they stand.
  @Test func stopsWordsThatWereHiddenInPart() throws {
    let packet = try covering(Self.held)
    let each = try places(packet.pages)
    let last = try #require(each.last?.areas.last)
    let places = each.map { place in
      LastLook.Place(
        page: place.page, areas: [place.areas.reduce(CGRect.null) { $0.union($1) }],
        text: place.text)
    }
    let first = try #require(each.last?.areas.first)
    let words = [("Nora", first), ("Ellis", last)].map {
      ($0, CGPoint(x: $1.minX + 1, y: $1.minY + 4))
    }
    #expect(try findings(tampered(packet, words), packet, knowing: places) == [])
    let copy = try tampered(packet, words) { context in
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fill(CGRect(x: last.minX - 1, y: 690, width: 300, height: 40))
    }
    let found = try findings(copy, packet, knowing: places)
    #expect(found.contains(.heldText(Self.held, page: 2)))
  }

  /// In every other place that a PDF has, while the words also stand where they were left.
  @Test(arguments: [held, number]) func stopsWordsInTheRestOfTheFile(_ text: String) throws {
    let packet = try covering(text)
    let copy = try export(packet)
    #expect(try findings(copy, packet) == [])
    let table = Data("xref\n".utf8)
    for hidden in [
      "(\(text))", "<\(text.utf8.map { String($0, radix: 16) }.joined())>",
      "<< /Type /Metadata /Length 30 >>\nstream\nabout \(text) and others\nendstream",
      "<< /Type /Page /Contents 901 0 R >>\nendobj\n901 0 obj\n"
        + "<< /Length 30 >>\nstream\n(\(text)) Tj\nendstream",
    ] {
      var bytes = copy
      let place = try #require(bytes.range(of: table))
      bytes.insert(contentsOf: Data("900 0 obj\n\(hidden)\nendobj\n".utf8), at: place.lowerBound)
      let found = try findings(bytes, packet)
      #expect(found.contains(.heldText(text, page: nil)), "\(hidden): \(found)")
    }
  }

  /// In the instructions of the very page where they were left, as something that isn't drawn.
  @Test(arguments: [held, number]) func stopsWordsThatAreOnlyInTheInstructions(_ text: String)
    throws
  {
    let packet = try covering(text)
    let copy = try export(packet)
    // A number is written in one piece, so the bytes say it where it was left.
    #expect(try contains(text, in: copy) == (text == Self.number))
    let file = CopyFile(copy)
    let number = try #require(file.contentsOfPages[1].first)
    #expect(file.contentsOfPages.count == 3 && Set(file.contentsOfPages.joined()).count == 3)
    let object = try #require(file.objects.first { $0.number == number })
    let body = try #require(object.body)
    var instructions = try #require(
      expanded(copy).dropFirst().map { String(decoding: $0, as: UTF8.self) }
        .filter { $0.contains("3 Tr") }.dropFirst().first)
    instructions += "\n% \(text)\n"
    var bytes = copy
    let start = try #require(bytes.range(of: Data("\(number) 0 obj".utf8)))
    let end = try #require(bytes.range(of: body, in: start.upperBound..<bytes.count))
    bytes.replaceSubrange(
      start.lowerBound..<end.upperBound,
      with: Data(
        "\(number) 0 obj\n<< /Length \(instructions.utf8.count) >>\nstream\n\(instructions)".utf8))
    let found = try findings(bytes, packet)
    #expect(found.contains(.heldText(text, page: nil)), "\(found)")
  }
}
